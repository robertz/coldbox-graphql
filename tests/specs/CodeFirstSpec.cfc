/**
 * Code-first schema end-to-end: SDL generated from the annotated beans and services under
 * tests/resources/fixtures/codefirst, alone and merged with a hand-written file.
 */
component extends="fixtures.SpecBase" appMapping="/tests/resources/App" {

	function beforeAll(){
		super.beforeAll();
		variables.root     = expandPath( "/fixtures/codefirst" );
		variables.codeOnly = {
			"modelPaths"   : [ "fixtures.codefirst.models" ],
			"servicePaths" : [ "fixtures.codefirst.services" ],
			"authorizer"   : roleAuthorizer(),
			"loaders"      : { "makers" : function( keys, context ){ return {}; } }
		};
		variables.graphQLService = buildService( variables.codeOnly );
		variables.mixedService   = buildService( {
			"modelPaths"          : [ "fixtures.codefirst.models" ],
			"servicePaths"        : [ "/fixtures/codefirst/services" ],
			"schemaPaths"         : [ "/fixtures/codefirst/schema" ],
			"resolverBasePackage" : "fixtures.codefirst.resolvers",
			"authorizer"          : roleAuthorizer(),
			"loaders"             : variables.codeOnly.loaders
		} );
	}

	function run(){
		describe( "Schema generated from annotated classes", function(){

			it( "matches the expected SDL, the same on every engine", function(){
				expect( trim( variables.graphQLService.getGeneratedSDL() ) )
					.toBe( trim( fileRead( variables.root & "/expected.graphqls" ) ) );
			} );

			it( "leaves out unannotated classes, ignored properties and unannotated or private functions", function(){
				var schema = variables.graphQLService.printSchema();

				expect( schema ).notToInclude( "Unlisted" );
				expect( schema ).notToInclude( "passwordHash" );
				expect( schema ).notToInclude( "notExposed" );
				expect( schema ).notToInclude( "helper" );
			} );

			it( "keeps a read-only property out of the input", function(){
				var result = ask( variables.graphQLService, '{ __type( name: "WidgetInput" ) { inputFields { name } } }' );
				var names  = namesOf( result.data.__type.inputFields );

				expect( names ).toInclude( "name" );
				expect( names ).notToInclude( "createdAt" );
			} );

			it( "carries doc comments through as descriptions", function(){
				var result = ask( variables.graphQLService, '{ __type( name: "Widget" ) { description } }' );

				expect( result.data.__type.description ).toBe( "A thing we sell." );
			} );

			it( "reads annotations given as attributes as well as doc comment tags", function(){
				var sdl = variables.graphQLService.getGeneratedSDL();

				expect( sdl ).toInclude( "type Tag {" );
				expect( sdl ).toInclude( "input TagInput {" );
				expect( sdl ).toInclude( "tags: [Tag!]" );
				expect( sdl ).toInclude( "tags: [String!]" );
			} );

		} );

		describe( "Operations generated from service methods", function(){

			it( "answers a query from a bean, nested beans, lists and an inherited date included", function(){
				var result = ask( variables.graphQLService, "{ widget( id: 4 ) { id name price stock active createdAt maker { name } tags { label } } }" );

				expect( result.errors ).toBeEmpty();
				expect( result.data.widget.id ).toBe( "4" );
				expect( result.data.widget.name ).toBe( "Widget 4" );
				expect( result.data.widget.price ).toBe( 9.5 );
				expect( result.data.widget.stock ).toBe( 3 );
				expect( result.data.widget.active ).toBeTrue();
				expect( result.data.widget.createdAt ).toBe( "2026-01-31T09:30:00Z" );
				expect( result.data.widget.maker.name ).toBe( "Acme" );
				expect( result.data.widget.tags[ 1 ].label ).toBe( "new" );
			} );

			it( "leaves an argument that wasn't given to the function's own default", function(){
				var byDefault = ask( variables.graphQLService, "{ widgets { id } }" );
				var asked     = ask( variables.graphQLService, "{ widgets( limit: 3 ) { id } }" );

				expect( byDefault.errors ).toBeEmpty();
				expect( arrayLen( byDefault.data.widgets ) ).toBe( 2 );
				expect( arrayLen( asked.data.widgets ) ).toBe( 3 );
			} );

			it( "passes context and env to parameters of those names, and keeps them out of the schema", function(){
				var result = ask( service = variables.graphQLService, query = "{ whoAmI }", context = { "user" : "rob" } );

				expect( result.errors ).toBeEmpty();
				expect( result.data.whoAmI ).toBe( "rob asked for whoAmI" );
				expect( variables.graphQLService.getGeneratedSDL() ).toInclude( "whoAmI: String" );
			} );

			it( "hands a mutation its input as an instance of the bean, nested beans included", function(){
				var result = ask(
					service        = variables.graphQLService,
					query          = "mutation( $w: WidgetInput! ){ saveWidget( input: $w ) }",
					queryVariables = { "w" : { "name" : "Nut", "maker" : { "name" : "Bolt Co" }, "tags" : [ "a", "b" ] } }
				);

				expect( result.errors ).toBeEmpty();
				expect( result.data.saveWidget ).toBe( "Widget|Nut|Bolt Co|a,b|no stock" );
			} );

			it( "names a mutation field after the annotation's value", function(){
				var result = ask( variables.graphQLService, 'mutation { renameWidget( id: 2, name: "New" ) { id name } }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data.renameWidget.name ).toBe( "New" );
			} );

			it( "reports an exception in a service method as an error on that field", function(){
				var result = ask( variables.graphQLService, 'mutation { renameWidget( id: "x", name: "New" ) { id } }' );

				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].path ).toBe( [ "renameWidget" ] );
			} );

			it( "builds services through WireBox by default, so they get their dependencies", function(){
				var result = ask( variables.graphQLService, '{ greet( name: "Rob" ) }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data.greet ).toBe( "Hello, Rob" );
			} );

			it( "builds services through instanceFactory when one is given", function(){
				var settings = duplicate( variables.codeOnly );
				var asked    = [];
				settings.instanceFactory = function( classPath, meta, kind ){
					arrayAppend( asked, meta.simpleName );
					var instance = createObject( "component", classPath );
					if( meta.simpleName == "GreetingService" ){
						instance.setGreeting( "Howdy" );
					}
					return instance;
				};

				var result = ask( buildService( settings ), '{ greet( name: "Rob" ) }' );
				arraySort( asked, "text" );

				expect( result.errors ).toBeEmpty();
				expect( result.data.greet ).toBe( "Howdy, Rob" );
				expect( asked ).toBe( [ "AdminService", "GreetingService", "WidgetService" ] );
			} );

		} );

		describe( "Generated and hand-written schema together", function(){

			it( "extends a hand-written Query instead of declaring a second one", function(){
				var result = ask( variables.mixedService, '{ version greet( name: "Rob" ) }' );

				expect( variables.mixedService.getGeneratedSDL() ).toInclude( "extend type Query" );
				expect( result.errors ).toBeEmpty();
				expect( result.data.version ).toBe( "1.2.3" );
				expect( result.data.greet ).toBe( "Hello, Rob" );
			} );

			it( "lets a hand-written extension and resolver add a field to a generated type", function(){
				var result = ask( variables.mixedService, "{ widget( id: 7 ) { name shelfCode } }" );

				expect( result.errors ).toBeEmpty();
				expect( result.data.widget.shelfCode ).toBe( "widget-7" );
			} );

		} );

		describe( "Code-first configuration errors", function(){

			it( "names the property whose type has no GraphQL equivalent", function(){
				expect( function(){
					buildService( { "modelPaths" : [ "fixtures.codefirst.bad.unmappable" ] } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "Thing\.extras.*graphqlField" );
			} );

			it( "names both functions that declare the same field", function(){
				expect( function(){
					buildService( { "servicePaths" : [ "fixtures.codefirst.bad.duplicate" ] } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "Query\.ping is declared twice.*FirstService\.ping.*SecondService\.other" );
			} );

			it( "fails when a generated type is also written by hand", function(){
				expect( function(){
					buildService( {
						"modelPaths"  : [ "fixtures.codefirst.models" ],
						"schemaPaths" : [ "/fixtures/codefirst/bad/clash" ]
					} );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "Widget" );
			} );

			it( "fails for a model path that doesn't exist", function(){
				expect( function(){
					buildService( { "modelPaths" : [ "fixtures.codefirst.nowhere" ] } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "modelPaths" );
			} );

			it( "fails when instanceFactory isn't a function", function(){
				var settings = duplicate( variables.codeOnly );
				settings.instanceFactory = "nope";

				expect( function(){
					buildService( settings );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "instanceFactory" );
			} );

		} );

		describe( "BoxLang annotation syntax", function(){

			it( "reads @graphqlType( ""Name"" ) annotations from .bx classes on BoxLang", function(){
				if( !structKeyExists( server, "boxlang" ) ){
					return;
				}
				var service = buildService( {
					"modelPaths"   : [ "fixtures.bxsyntax" ],
					"servicePaths" : [ "fixtures.bxsyntax" ]
				} );
				var result = ask( service, "{ gears { id teeth } }" );

				expect( service.getGeneratedSDL() ).toInclude( "input GearIn {" );
				expect( result.errors ).toBeEmpty();
				expect( result.data.gears[ 1 ].teeth ).toBe( 12 );
			} );

		} );
	}

}
