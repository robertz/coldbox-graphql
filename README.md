# coldbox-graphql

A schema-agnostic ColdBox module that wraps [graphql-java](https://www.graphql-java.com/) (vendored, v26.0) to serve a GraphQL API. The module ships with zero domain schema of its own — it parses `.graphqls` files you supply, generates schema from annotated CFCs (*Code-first schema* below), or both, wires resolvers by convention, and exposes a standard `POST /graphql` endpoint.

It is the ColdBox edition of [bx-graphql](https://github.com/robertz/bx-graphql), with the same features: code-first types, operations and CRUD from annotations, authorization guards, batch loading, custom scalars, interfaces and unions, error masking and query limits.

Depends on [cbjavaloader](https://forgebox.io/view/cbjavaloader) to load its vendored jars at boot. Verified end-to-end (the full spec suite, including real HTTP round-trips) on Lucee 5.4.8.2 and Adobe ColdFusion 2023 (update 26). See **Engine compatibility** below.

## Installation

```bash
box install coldbox-graphql
```

The HTTP route is registered automatically at startup, mirroring whatever you set as `basePath` (default `/graphql`) — nothing to wire up.

### BoxLang 1.8.0+

For a BoxLang app, [bx-graphql](https://github.com/robertz/bx-graphql) is the native edition of this module, with the same features and its own test suite. This module also runs on BoxLang, where there is nothing else to do. cbjavaloader uses BoxLang's native request classloader, so the module loads and wires everything — including implementing `graphql.schema.DataFetcher` from your resolver CFCs — without touching `Application.bx`. Verified end-to-end on BoxLang 1.19.0 with zero `Application.bx` changes, and without the bx-compat-cfml module.

Note: ColdBox 7.5.2 does not boot cleanly on BoxLang 1.16.0 in this testing (an internal interceptor-metadata mismatch fails before any module even loads) — use **ColdBox 8+** with BoxLang. Likewise TestBox needs **7+** for BoxLang (5.x assumes a `server.coldfusion` key that doesn't exist on BoxLang's `server` scope). Neither is specific to this module; both are noted here because they'll block you before you get anywhere near it.

### Lucee / Adobe ColdFusion — one required step

In your app's `Application.cfc`:

```cfscript
this.javaSettings = {
    loadPaths               : [ "/modules_app/coldbox-graphql/lib" ], // adjust to your module install path
    loadColdFusionClassPath : true,
    reloadOnChange          : false
};
```

This is required because `createDynamicProxy()` — used to implement `graphql.schema.DataFetcher` from your resolver CFCs — has no per-call classpath override the way `createObject()` or cbjavaloader do; it can only resolve interfaces already on the real application classpath. This isn't a config choice within the module's control: on these two engines, cbjavaloader loads jars into an *isolated* classloader, and mixing objects from that loader with a `createDynamicProxy()` result throws a "No matching Method/Function" error at the first point they interact — same class, same jar, but two different classloaders producing incompatible runtime types (confirmed empirically while building this). So on Lucee/ACF the module uses plain `createObject()` exclusively instead — cbjavaloader is still loaded as a dependency but genuinely unused for object creation on these two engines — and that requires the classes on the real classpath via `this.javaSettings`.

## Adding your schema

Create a `graphql/schema/` directory at your app root and put your `.graphqls` files there:

```
myapp/
├── config/
├── graphql/
│   └── schema/
│       ├── schema.graphqls
│       └── widgets.graphqls
├── handlers/
├── models/
└── ...
```

Point `schemaPaths` at the directory — every `*.graphqls` file in it is parsed and merged into one schema automatically (see `resolveSchemaFiles()` in `models/GraphQLService.cfc`):

```cfscript
moduleSettings = {
    "coldbox-graphql" = {
        schemaPaths : [ "/graphql/schema" ]
    }
};
```

### Example: splitting a schema across files

`graphql/schema/schema.graphqls` — operations:

```graphql
type Query {
    widget(id: ID!): Widget
    widgets: [Widget!]!
}

type Mutation {
    createWidget(name: String!): Widget!
}
```

`graphql/schema/widgets.graphqls` — the domain type it refers to:

```graphql
type Widget {
    id: ID!
    name: String!
    slug: String
}
```

Both files get parsed and merged before validation, so forward references across files (`Widget` used in `schema.graphqls`, defined in `widgets.graphqls`) resolve fine regardless of file order. You can also split operations themselves across files with GraphQL's `extend` keyword — e.g. a `widgets.graphqls` that starts with `extend type Query { widget(id: ID!): Widget }` instead of defining `Query` directly — useful once you have enough domains that a single growing `Query`/`Mutation` block gets unwieldy.

A single `schemaPaths` entry can also point directly at one file, or a wildcard like `/graphql/schema/*.graphqls`, if you'd rather be explicit than glob a whole directory.

## Module settings

Set these in your app's `config/ColdBox.cfc`:

```cfscript
moduleSettings = {
    "coldbox-graphql" = {
        schemaPaths          : [ "/graphql/schema" ],
        resolverBasePackage  : "models.resolvers",
        basePath             : "/graphql",
        enableIntrospection  : true
    }
};
```

| Setting | Required | Default | Description |
|---|---|---|---|
| `schemaPaths` | Yes, unless `modelPaths` or `servicePaths` is set | `[]` | Array of paths to `.graphqls` files. Each entry may be a literal file, a directory (all `*.graphqls` files in it), or a wildcard (`/path/*.graphqls`). All files are parsed and merged into one schema. Module load fails fast if any path doesn't resolve to a file. See *Adding your schema* above for the recommended `graphql/schema/` layout. |
| `resolverBasePackage` | Yes, unless `modelPaths` or `servicePaths` is set | `models.resolvers` | WireBox package resolvers live under. Must point to a directory reachable from your app root (WireBox resolves it the same way it resolves any dotted component path). |
| `modelPaths` | No | `[]` | Packages (searched recursively) of CFCs marked `@graphqlType` / `@graphqlInput` / `@graphqlEnum`. See *Code-first schema*. |
| `servicePaths` | No | `[]` | Packages (searched recursively) of CFCs whose functions are marked `@graphqlQuery` / `@graphqlMutation`. |
| `basePath` | No | `/graphql` | The URL the module registers `POST` for automatically at startup. |
| `enableIntrospection` | No | `true` | `false` refuses `__schema` / `__type` queries; `__typename` still works. |
| `authorizer` | When anything is marked `@graphqlRequires` | — | `( requirement, context, info ) => boolean`. See *Authorization*. |
| `loaders` | No | `{}` | `{ name : ( keys, context ) => values }`. See *Batch loading*. |
| `scalars` | No | `{}` | `{ ScalarName : { serialize, parseValue, parseLiteral? } }`. See *Custom scalars*. |
| `customScalarProvider` | No | `""` | WireBox mapping name of a CFC that returns prebuilt `GraphQLScalarType` instances. See *Custom scalars*. |
| `onError` | No | — | `( detail ) => {}`, called once per error. See *Errors*. |
| `maskErrors` | No | `false` | `true`, or `( detail ) => message`: what a client is told when a resolver throws. See *Errors*. |
| `maxQueryDepth` | No | — | A whole number above zero. A query nested deeper is refused before any resolver runs. See *Limiting queries*. |
| `maxQueryComplexity` | No | — | A whole number above zero. A query asking for more fields is refused before any resolver runs. |
| `instanceFactory` | No | WireBox | `( classPath, meta, kind ) => instance`, to build services, resolvers and input beans yourself. `kind` is `"service"` or `"resolver"` (asked once, the instance is kept) or `"input"` (asked for every input bean: return a new one each time). `classPath` is the dotted component path; `meta` its metadata as the module reads it. |

Function settings are closures in `config/ColdBox.cfc`. Every setting is checked when the module loads, and a bad one fails it with `ColdboxGraphQL.ConfigurationException`.

## Resolver convention

For a schema type `TypeName` with field `fieldName`, the module looks for a WireBox mapping at `{resolverBasePackage}.{TypeName}Resolver` and, if it exists and implements a `fieldName()` method, calls it. Otherwise it falls back to reading a same-named key off the parent object (graphql-java's `PropertyDataFetcher`). This means **you only write a resolver for fields that need custom logic**; a struct with matching keys just works.

When the parent is a CFC instance rather than a struct, the fallback reads the field through `get{FieldName}()` — generated by `accessors="true"` or written by hand — else a public member of that name, else null.

Resolver methods receive four named arguments:

```cfscript
any function fieldName( any source, struct args, any context, any env ){
    // source  — the parent object (struct/whatever the parent resolver returned).
    //           NULL for root Query/Mutation fields — don't mark it `required`.
    // args    — the field's GraphQL arguments, as an ordinary CFML struct/array (graphql-java's
    //           maps and lists made structs and arrays; every other value as it was coerced,
    //           so a custom scalar's parseValue result arrives as is).
    // context — the ColdBox `event` (RequestContext) for the current request, so you can
    //           reach rc/prc, headers, session, etc. via the normal ColdBox API.
    // env     — the raw graphql.schema.DataFetchingEnvironment, for advanced use.
}
```

The context travels in graphql-java's `GraphQLContext` (key `coldboxgraphql.context`); it is still also graphql-java's deprecated single context object, so resolvers that read `env.getContext()` keep working.

### Example

`schema.graphqls`:

```graphql
type Query {
    widget(id: ID!): Widget
}

type Widget {
    id: ID!
    name: String
    slug: String
}
```

`models/resolvers/QueryResolver.cfc`:

```cfscript
component {
    property name="widgetService" inject="WidgetService";

    any function widget( any source, required struct args, any context, any env ){
        return widgetService.get( args.id ); // returns a struct with id/name/slug
    }
}
```

No `WidgetResolver.cfc` is needed at all — `id`, `name`, and `slug` all resolve off the struct `widget()` returned. If you later need `slug` computed rather than stored, add `models/resolvers/WidgetResolver.cfc` with just a `slug()` method; `id` and `name` keep resolving automatically.

### Mutations

`Mutation` gets no special treatment — it's just another object type, so it follows the exact same `{resolverBasePackage}.{TypeName}Resolver` convention as `Query`, with the same four named arguments.

```graphql
type Mutation {
    createWidget(name: String!): Widget!
    deleteWidget(id: ID!): Boolean!
}
```

`models/resolvers/MutationResolver.cfc`:

```cfscript
component {
    property name="widgetService" inject="WidgetService";

    any function createWidget( any source, required struct args, any context, any env ){
        return widgetService.create( args.name );
    }

    boolean function deleteWidget( any source, required struct args, any context, any env ){
        return widgetService.delete( args.id );
    }
}
```

Per the GraphQL spec, top-level mutation fields in one request execute serially, in the order they appear in the query; graphql-java handles that itself.

## Code-first schema

Instead of (or as well as) writing `.graphqls` files and resolvers, annotate the CFCs you already have. The module generates SDL from them, merges it with any hand-written files, and wires each generated `Query` / `Mutation` field straight to its function.

```cfscript
moduleSettings = {
    "coldbox-graphql" = {
        modelPaths   : [ "models.beans" ],
        servicePaths : [ "models.services" ]
    }
};
```

An entry is a dotted package (`models.beans`), a path from the app root or a mapping (`/models/beans`), or a single class. Packages are searched recursively.

### Writing annotations

An annotation can be a doc comment tag or an attribute, on any engine:

```cfscript
/**
 * A thing we sell.
 * @graphqlType
 * @graphqlInput
 */
component accessors="true" {

    /** @graphqlId */
    property name="id" type="numeric";

    property name="tags" type="array" graphqlField="[Tag!]" graphqlInputField="[String!]";

}
```

A tag goes on its own line of a doc comment, or after the description on the same line (`/** When saved. @graphqlReadOnly */`). The doc comment's description becomes the GraphQL description. On BoxLang, `.bx` classes under the same paths are read too, with BoxLang's annotation syntax (`@graphqlType( "Widget" )`); in a `.cfc`, write `@graphqlType Widget`.

### Beans become types and inputs

```cfscript
/**
 * A thing we sell.
 * @graphqlType
 * @graphqlInput
 */
component accessors="true" {

    /** @graphqlId */
    property name="id" type="numeric";

    /** What it's called on the shelf. */
    property name="name" type="string" required="true";

    property name="maker" type="models.beans.Maker";

    property name="tags" type="array" graphqlField="[Tag!]" graphqlInputField="[String!]";

    /** @graphqlReadOnly */
    property name="createdAt" type="date";

    property name="passwordHash" type="string" graphqlIgnore;

}
```

generates

```graphql
scalar DateTime

"""A thing we sell."""
type Widget {
    createdAt: DateTime
    id: ID
    maker: Maker
    """What it's called on the shelf."""
    name: String!
    tags: [Tag!]
}

"""A thing we sell."""
input WidgetInput {
    id: ID
    maker: MakerInput
    """What it's called on the shelf."""
    name: String!
    tags: [String!]
}
```

Only annotated classes are exposed. Within one, every property is a field unless ignored, inherited properties included (parents' first). Fields come out in alphabetical order within each class, and the generated SDL is the same on every engine: Lucee reports a class's properties and functions alphabetically, so declaration order can't be kept.

| Annotation | On | Meaning |
|---|---|---|
| `@graphqlType` or `@graphqlType Name` | class | Emit `type Name`. Default name: the class's simple name. |
| `@graphqlInput` or `@graphqlInput Name` | class | Emit `input Name`. Default name: `{SimpleName}Input`. |
| `@graphqlId` | property | The field is an `ID`. |
| `@graphqlField SDL-type` | property | The field's type, verbatim (so include any `!`). |
| `@graphqlInputField SDL-type` | property | The same, for the input only. Without it the input uses `@graphqlField`'s. |
| `@graphqlReadOnly` | property | In the type, not the input. |
| `@graphqlWriteOnly` | property | In the input, not the type. |
| `@graphqlIgnore` | property | In neither. |
| `@graphqlDeprecated why` | property, function | Marks the type's field `@deprecated`. A doc comment's `@deprecated why` does the same. |
| `@graphqlField` or `@graphqlField SDL-type` | function | The function is a field of the type (not the input). See *Functions as fields*. |
| `@graphqlImplements Node, Named` | class | The type `implements` those interfaces. See *Interfaces and unions*. |
| `@graphqlEnum A, B, C` | class | Emit `enum {SimpleName}` with those values, and nothing else from the class. See *Enums*. |
| `@graphqlCrud ServiceName` | class | Generate get, list, save and delete fields, carried out by that service. See *CRUD from a bean*. |
| `@graphqlCrudNames list=people` | class | Rename those fields. |
| `@graphqlRequires what` | class, property, function | Guarded: see *Authorization*. |

| CFML type | GraphQL type |
|---|---|
| `string` | `String` |
| `boolean` | `Boolean` |
| `integer`, `int` | `Int` |
| `numeric`, `float`, `double` | `Float` |
| `long` | `Long` |
| `date`, `datetime` | `DateTime` |
| an annotated class (`Maker`, `models.beans.Maker`) | its type; its input when used in an input or as an argument |
| `Something[]` | `[Something!]` |
| `array`, `struct`, `any`, anything else | none: state it with `@graphqlField`, or module load fails naming the property |

`required="true"` adds `!`. `DateTime` and `Long` are declared for you when a generated field uses them.

Name another class by its full dotted path (`type="models.beans.Maker"`): CFML looks a bare name up relative to the file that uses it. On Lucee, a setter typed `integer` refuses CFML numbers, so type such a property `numeric` and state `graphqlField="Int"`.

### Functions as fields

A public function on a bean marked `@graphqlField` is a field of its type, called on the bean when asked for. Its parameters become the field's arguments exactly as a service function's do, `context`, `env` and `args` included.

```cfscript
/**
 * The name, as a URL would have it.
 * @separator What goes between the words.
 * @graphqlField
 */
string function slug( string separator = "-" ){
    return lcase( replace( variables.name, " ", arguments.separator, "all" ) );
}
```

```graphql
"""The name, as a URL would have it."""
slug(
    """What goes between the words."""
    separator: String! = "-"
): String
```

`@graphqlField Maker` states the return type verbatim.

### Enums

```cfscript
/**
 * Where a widget is in its life.
 * @graphqlEnum ACTIVE, PAUSED, RETIRED
 */
component {
}
```

generates `enum Status { ACTIVE PAUSED RETIRED }`, named after the class. The values are strings in CFML, so a property or parameter that holds one is typed `string` and names the enum:

```cfscript
property name="status" type="string" graphqlField="Status";

string function byStatus( string status = "ACTIVE" graphqlType="Status" ){ ... }
```

Typing it as the class (`type="Status"`) fails at module load, since the engine would refuse the string.

### Service functions become queries and mutations

```cfscript
component {

    /**
     * One widget by id.
     * @graphqlQuery
     */
    models.beans.Widget function widget( required numeric id graphqlType="ID!", any context ){ ... }

    /**
     * @graphqlQuery
     * @graphqlReturns [Widget!]!
     */
    array function widgets( numeric limit = 20 ){ ... }

    /** @graphqlMutation */
    models.beans.Widget function saveWidget( required models.beans.Widget input ){ ... }

    /** @graphqlMutation renameWidget */
    models.beans.Widget function rename( required numeric id graphqlType="ID!", required string name ){ ... }

}
```

generates

```graphql
type Query {
    """One widget by id."""
    widget( id: ID! ): Widget
    widgets( limit: Float! = 20 ): [Widget!]!
}

type Mutation {
    renameWidget( id: ID!, name: String! ): Widget
    saveWidget( input: WidgetInput! ): Widget
}
```

- The function must be public. The field takes the function's name, or the annotation's value.
- Each parameter becomes an argument, its type mapped as above and `!` added when `required`. `graphqlType="..."` on a parameter states the type verbatim instead.
- A default that is a plain string, number or boolean is written into the schema, and makes the argument non-null: `limit: Float! = 20` can be left out, but not given as null. An argument the query leaves out isn't passed, so the function's own default applies whether or not it could be written into the schema.
- A doc comment's `@parameterName ...` line becomes that argument's description. `@graphqlDeprecated why`, or a doc comment's `@deprecated why`, marks the field deprecated.
- Parameters named `context` and `env` receive what a resolver's would, and `args` the arguments as plain structs and arrays. None of the three is an argument in the schema.
- Annotated functions inherited from a parent class count. When a parent and its child are both scanned, the field goes to the child, so the child's instance is the one called; that holds when the child overrides the function with the annotation repeated, too. Two scanned classes that supply the same field with neither descending from the other fail at module load.
- The return type is mapped from the function's; `@graphqlReturns ...` states it verbatim, and is needed for `array`, `struct`, `any` or no declared type.
- A parameter typed as an `@graphqlInput` class receives an instance of that class, filled through its setters. So do nested beans, and lists of them: a property typed `Tag[]`, or typed `array` with `graphqlInputField="[TagInput!]"`. Text for a parameter or property typed `date` becomes a date. Type the parameter `struct` (with `graphqlType="WidgetInput!"`) to receive the plain struct.
- An argument given as `null` reaches the function as null when the parameter has no default. When it has one, the null is refused rather than quietly replaced, because CFML gives a parameter its default whenever it receives null: a plain default is refused by the schema (the argument is non-null), and a default that is an expression (`since = now()`) by an error on that field (`ColdboxGraphQL.NullArgument`).
- A key given as `null` sets that property to null; a key left out leaves it alone. Both read as null on the bean afterwards, so to tell them apart take `args` as well and look at its keys: `arrayFindNoCase( structKeyArray( args.input ), "price" )` (`structKeyExists()` is false for a null).
- Services are built once, at module load, through WireBox (so `inject` works), or `instanceFactory` if given, and that one instance answers every request whatever scope WireBox gives the class: keep services stateless. Input beans are built through WireBox for every argument.

No operations are generated from a bean alone: a bean doesn't say how it's loaded or saved. `@graphqlCrud` names the service that does.

### CRUD from a bean

```cfscript
/**
 * @graphqlType
 * @graphqlInput
 * @graphqlCrud WidgetService
 */
component accessors="true" {

    /** @graphqlId */
    property name="id" type="numeric";

    property name="name" type="string" required="true";

}
```

`WidgetService` is a class under `servicePaths`, found by its simple name; two classes of that name there fail at module load. Each of these functions it has becomes a field, with no annotation needed on the function:

| Service function | Generated field |
|---|---|
| `get( id )` | `widget( id: ID! ): Widget` on `Query` |
| `list()` | `widgets: [Widget!]!` on `Query`, with `limit` and `offset` if it has them |
| `save( widget )` | `saveWidget( input: WidgetInput! ): Widget` on `Mutation` |
| `delete( id )` | `deleteWidget( id: ID! ): Boolean` on `Mutation` |

- A function the service doesn't have makes no field. Neither does `save` when the bean isn't an `@graphqlInput`.
- The bean needs exactly one `@graphqlId` property; the `id` argument takes that property's name.
- The functions' parameters can be called anything: the first one that isn't `context`, `env` or `args` receives the id, or the bean filled from the input. `save` creates or updates, as the service sees fit; `delete` answers with the boolean it returns.
- The list's name is the type's with an `s`. `@graphqlCrudNames list=people, get=personById` on the bean renames any of `get`, `list`, `save` and `delete`.
- `@graphqlRequires` on the service or its functions guards these fields as it does any other.
- A generated field that a service function already declares fails at module load.

#### Paging a list

Parameters of `list()` named `limit` and `offset` become `Int` arguments of the list field, and the query's values are passed to them:

```cfscript
array function list( numeric limit = 25, numeric offset = 0 ){
    return queryExecute(
        "SELECT id, name FROM widgets ORDER BY id OFFSET :offset ROWS FETCH NEXT :limit ROWS ONLY",
        { offset : { value : arguments.offset, cfsqltype : "integer" }, limit : { value : min( arguments.limit, 100 ), cfsqltype : "integer" } },
        { returntype : "array" }
    );
}
```

That makes `widgets( limit: Int! = 25, offset: Int! = 0 ): [Widget!]!`. Declare either, both or neither; one left out of the query takes the function's default. The values arrive as the client sent them, so cap `limit` and refuse negatives in the function. Other parameters of `list()` aren't arguments: for filtering and sorting, write a `@graphqlQuery` function.

### Mixing with hand-written schema

Generated SDL is merged with whatever `schemaPaths` supplies. When a hand-written file declares `Query` or `Mutation`, the generated fields are added with `extend type`. A hand-written `extend type Widget { slug: String }` plus a `WidgetResolver.cfc` with a `slug()` method adds a computed field to a generated type.

Declaring the same type by hand and by annotation, or the same field from two service functions, fails at module load with `ColdboxGraphQL.ConfigurationException`.

`GraphQLService.getGeneratedSDL()` returns the generated SDL on its own; `printSchema()` returns the whole executable schema as SDL.

## Authorization

`@graphqlRequires what` guards a field. It goes on a service function, on a bean's property or `@graphqlField` function, on a method of a hand-written `{Type}Resolver`, or on any of those classes to cover everything in it. Before a guarded field is read or its function called, `authorizer` is asked:

```cfscript
authorizer : ( requirement, event, info ) => event.getPrivateValue( "user" ).hasRole( requirement )
```

`requirement` is the annotation's value (`""` for a bare `@graphqlRequires`), the second argument is the context (the ColdBox event, for a request through the module's endpoint), and `info` is `{ type, field, args }`. Anything but `true` refuses the field: it resolves to null, with `Not authorized: Query.secrets` in `errors` (type `ColdboxGraphQL.NotAuthorized`), and the rest of the query carries on. A property's or function's own annotation replaces its class's, and a class without one takes its nearest parent's, so a guard on a base class covers what its children expose.

A guard on a bean's class covers its properties in the type (an input isn't guarded). One on a resolver class covers that resolver's methods, not the fields read straight off the parent. A field written only in a `.graphqls` file, with no resolver method, has nothing to carry the annotation: give it a resolver method, or check the context where its parent is loaded.

Marking anything `@graphqlRequires` without setting `authorizer` fails at module load.

## Batch loading

A list of 50 widgets that each look up their maker is 50 lookups. A loader turns them into one:

```cfscript
loaders : {
    "makers" : ( keys, event ) => makerService.byIds( keys )
}
```

```cfscript
/** @graphqlField Maker */
function maker( any env ){
    return arguments.env.getDataLoader( "makers" ).load( variables.makerId );
}
```

`load()` returns a promise, which the function returns as it is. graphql-java gathers the keys asked for across that level of the query, drops repeats, and calls the loader once. The loader returns a struct of values by key (a key it has nothing for resolves to null), or an array with one value per key in the keys' order. Any resolver can use a loader the same way, through its `env` argument. Loaded values last for one request.

## Interfaces and unions

Write the interface or union in a `.graphqls` file. A generated type joins an interface with `@graphqlImplements Named`, and a union by being listed in it (`union Found = Book | Film`).

For a field typed as an interface or union, the concrete type of each value is worked out in this order:

1. `{resolverBasePackage}.{InterfaceOrUnion}Resolver`, if it has a `resolveType( value, context, env )` method: it returns the type's name.
2. A struct's `__typename` key.
3. A CFC instance's class: the type generated from it, else its simple name.

A value none of these can place is an error on that field.

## Errors

Every error is a struct as the GraphQL spec has it:

```cfscript
{
    "message"    : "None left",                  // the exception's own message
    "path"       : [ "saveWidget" ],
    "locations"  : [ { "line" : 1, "column" : 12 } ],
    "extensions" : { "type" : "Shop.OutOfStock", "classification" : "DataFetchingException" }
}
```

`type` is the CFML exception type a resolver or service function threw; `classification` is graphql-java's (`ValidationError`, `InvalidSyntax`, `DataFetchingException`...). `path`, `locations` and `extensions` are left out when empty.

`onError` is called once per error with `{ message, rawMessage, path, locations, type, classification, exception? }` (`exception` being the one thrown, if any): the place to log what `errors` only summarizes.

### Masking

An exception's message can say more than a client should read: a table name, a file path. With `maskErrors : true`, whatever a resolver or service function throws reaches the client as `Internal server error`, with no `type`; `onError` still gets all of it. To let some messages through, give a function instead, whose answer is the message:

```cfscript
maskErrors : ( detail ) => left( detail.type, 5 ) == "Shop." ? detail.message : "Something went wrong"
```

Errors in the query itself and the module's own refusals (`ColdboxGraphQL.NotAuthorized`, `ColdboxGraphQL.NullArgument`) are never masked.

## Custom scalars

A `scalar` the schema declares needs its conversions. The simplest way is `scalars`:

```cfscript
scalars : {
    "Upper" : {
        "serialize"  : ( value ) => ucase( value ),   // a resolver's value, on its way out
        "parseValue" : ( value ) => ucase( value )    // an argument, on its way in
    }
}
```

What `parseValue` returns is what the resolver or service function receives — a date, a `java.time` value, a `BigDecimal` — not a copy turned to text on the way. `parseLiteral` (optional) handles a value written in the query itself rather than passed as a variable; it defaults to `parseValue`, given the literal as a plain string, number or boolean. Whatever a conversion throws becomes an entry in `errors`, not an exception (see *Engine compatibility* for one conversion that fails the whole request). A declared scalar with no conversions fails at module load.

Two need no configuration:

- `DateTime` — an ISO-8601 instant. Out: a CFML date, a `java.time` or `java.util` date, or an ISO string with an offset, always written in UTC (`2026-01-31T09:30:00Z`). In: the resolver receives the same normalized string.
- `Long` — a whole number up to 64 bits.

### A scalar built in Java

For full control, point `customScalarProvider` at a WireBox mapping for a CFC implementing `getScalars()`, returning an array of already-built `graphql.schema.GraphQLScalarType` instances. These take precedence over `scalars` and the built-in ones. Build them via the module's own `JavaClassFactory@coldbox-graphql` — not raw `createObject()` — so your scalar resolves graphql-java classes through the exact same classloader as everything else in the module (mixing classloaders throws a "No matching Method/Function" error where they interact):

```cfscript
// moduleSettings["coldbox-graphql"].customScalarProvider = "models.MyScalarProvider"
component {
    property name="javaClass" inject="JavaClassFactory@coldbox-graphql";

    array function getScalars(){
        var coercing = createDynamicProxy( new DateTimeCoercing(), [ "graphql.schema.Coercing" ] );
        var scalar = javaClass.create( "graphql.schema.GraphQLScalarType" )
            .newScalar()
            .name( "DateTime" )
            .description( "ISO-8601 date-time" )
            .coercing( coercing )
            .build();
        return [ scalar ];
    }
}
```

`DateTimeCoercing.cfc` implements `graphql.schema.Coercing`'s three methods (`serialize`, `parseValue`, `parseLiteral`) as ordinary CFML functions.

## HTTP endpoint

`POST {basePath}` (default `/graphql`) accepts the standard GraphQL request body:

```json
{ "query": "...", "variables": {}, "operationName": null }
```

and returns the standard shape:

```json
{ "data": { ... }, "errors": [ { "message": "...", "path": [ ... ], "extensions": { ... } } ] }
```

`errors` is left out when there are none. Validation errors and resolver exceptions are captured into `errors` — they never surface as raw ColdBox exception pages. A body that can't be run (not valid JSON, no `query`, `variables` that isn't an object) returns HTTP 400 in the same shape. An `operationName` that isn't a string is taken as not given.

## Executing queries from CFML

Inject `GraphQLService@coldbox-graphql` to run a query without HTTP — from a scheduled task, a websocket handler, or a test:

```cfscript
property name="graphQLService" inject="GraphQLService@coldbox-graphql";

result = graphQLService.execute(
    query          = "...",    // required
    queryVariables = {},       // optional — GraphQL $variables
    context        = event,    // optional — what resolvers, the authorizer and loaders get as context
    operationName  = ""        // optional — which operation to run, when the query holds several
);
// { data : ..., errors : [ ... ] }; errors is always present, empty on success
```

`handle( body, context )` does the same for a request body, given as a struct or as the JSON text it arrived as; a body that can't be run comes back as `{ data : null, errors : [ ... ] }` rather than an exception.

## Limiting queries

For an endpoint anyone can reach, bound what one query may ask for:

```cfscript
maxQueryDepth       : 8,
maxQueryComplexity  : 200,
enableIntrospection : false
```

Depth counts levels of nesting: `{ widget { name } }` is 2. Complexity counts fields: `{ widget { id name } }` is 3. A query over either limit comes back with one entry in `errors` and no data, and no resolver is called.

## Exposing the schema programmatically

`GraphQLService.getSchema()` returns the raw `graphql.schema.GraphQLSchema` object, and `getEngine()` the `graphql.GraphQL` engine itself. `printSchema()` gives the whole schema as SDL; for control over what's printed, use graphql-java's `SchemaPrinter` directly. Build it via `JavaClassFactory@coldbox-graphql`, same as everywhere else in the module:

```cfscript
component {
    property name="javaClass"      inject="JavaClassFactory@coldbox-graphql";
    property name="graphQLService" inject="GraphQLService@coldbox-graphql";

    function execute( event, rc, prc ){
        // Options suppress graphql-java's built-in directives (@skip, @include, etc.)
        // and the `schema { query: Query }` block.
        var options = javaClass.create( "graphql.schema.idl.SchemaPrinter$Options" )
            .defaultOptions()
            .includeDirectiveDefinitions( false )
            .includeSchemaDefinition( false );

        var printer = javaClass.create( "graphql.schema.idl.SchemaPrinter" ).init( options );
        event.renderData( type = "text", data = printer.print( graphQLService.getSchema() ) );
    }
}
```

This is separate from GraphQL's own introspection (`__schema`/`__type` queries over `POST {basePath}`, controlled by `enableIntrospection`).

## Engine compatibility

The module targets **Lucee** and **Adobe ColdFusion**, and the full spec suite passes on both: Lucee 5.4.8.2 and Adobe ColdFusion 2023 (update 26), each with the cbjavaloader + `this.javaSettings` setup described above. The module evens out what the two engines do differently (how annotations and defaults are reported, how booleans and numbers are kept, how arrays are passed). What it can't even out:

- **Numbers are doubles.** The module writes a whole number on an `ID` field as `"1"`, not `"1.0"`. A `Long` above 2^53 keeps its precision in `execute()`'s result, but ColdBox's JSON rendering turns it into a double.
- **Scalar errors on the way out.** Both engines' dynamic proxies wrap whatever a CFC throws, so graphql-java can't tell a custom scalar's conversion error from any other failure. A bad input value is still answered as an error in `errors`, as the GraphQL spec has it; a resolver value a scalar can't *serialize* fails the whole request (`data` null, one error) rather than only that field. `maskErrors` covers that error as it does a resolver's exception.
- **`integer` setters on Lucee.** A setter typed `integer` refuses CFML numbers: type the property `numeric` and state `graphqlField="Int"`.
- **Expression defaults on ACF.** ACF reports a parameter default that is an expression (`tag = lcase( "X" )`) by its value, so the module reads the function's source to tell a literal default from an expression. A function written in tags is taken at the metadata's word: there, keep defaults that should go into the schema literal.

For BoxLang, use [bx-graphql](https://github.com/robertz/bx-graphql), which is tested there.

## Not yet implemented

- Filtering and sorting for the lists `@graphqlCrud` generates
- Interfaces, unions and input unions generated from classes: they are written in SDL (see *Interfaces and unions*)
- Subscriptions

## Running the module's own tests

```bash
box install
```

then start `tests/resources/App` as a CommandBox server (webroot = that directory) and hit `/testrunner.cfm`. See `tests/resources/App/config/ColdBox.cfc` for the exact settings a consuming app needs (it *is* a minimal consuming app). The harness maps `/fixtures` to `tests/resources/fixtures`, the annotated classes, resolvers and schemas most specs build their own `GraphQLService` from (see `tests/resources/fixtures/SpecBase.cfc`).

### What's covered

138 specs across thirteen files, passing on both Lucee 5.4.8.2 and Adobe ColdFusion 2023 (update 26). `testrunner.cfm` lists the spec files itself rather than using TestBox's `directory` option, which finds no bundles on ACF.

- **`GraphQLServiceSpec.cfc`** — the resolver convention against the app's own singleton: property fallback, explicit-resolver precedence, missing-resolver-class fallback, and spec-shaped errors.
- **`GraphQLHandlerSpec.cfc`** — real HTTP POSTs against the running `/graphql` route: the happy path, malformed bodies (400s), `errors` left out on success, the ColdBox event as `context`, input-object variables with nested nulls, and a resolver with its own broken WireBox dependency surfacing as a real error.
- **`GraphQLServiceConfigSpec.cfc`** — startup config validation for `schemaPaths`.
- **`CodeFirstSpec.cfc`** — schema and operations generated from `fixtures/codefirst`, alone and merged with a hand-written file; `expected.graphqls` there is the SDL they should generate, the same on every engine.
- **`CodeFirstFeaturesSpec.cfc`** — enums, bean functions as fields, inherited functions, defaults and deprecation, lists and nulls in inputs, authorization, errors and `onError`, batch loaders, `instanceFactory`'s kinds.
- **`CrudSpec.cfc`** — `@graphqlCrud`, paging and its configuration errors.
- **`GuardsSpec.cfc`** — `@graphqlRequires` on properties and hand-written resolvers, and the context reaching resolvers and loaders.
- **`AbstractTypesSpec.cfc`** — interfaces and unions, including type resolution under concurrent first requests.
- **`ScalarsSpec.cfc`** — the built-in `DateTime` and `Long`, and ones given in `scalars`, as output, literal and variable.
- **`ClassInstanceSourceSpec.cfc`** — fields read from CFC instances rather than structs.
- **`ErrorMaskingSpec.cfc`** — `maskErrors`, as `true` and as a function.
- **`HandleSpec.cfc`** and **`RequestOptionsSpec.cfc`** — `handle()`, `operationName`, `maxQueryDepth`, `maxQueryComplexity` and `enableIntrospection`.
