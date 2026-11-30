/**
 * The rest of the code-first schema, over the same fixtures as CodeFirstSpec: enums, bean
 * functions as fields, inherited service functions, defaults and deprecation, lists and
 * nulls in inputs, authorization, errors, batch loaders and instanceFactory's kinds.
 */
component extends="fixtures.SpecBase" appMapping="/tests/resources/App" {

	function beforeAll(){
		super.beforeAll();
		// appended through variables: ACF copies an array assigned to a local
		variables.loaderCalls = [];
		variables.seenErrors  = [];
		variables.settings = {
			"modelPaths"   : [ "fixtures.codefirst.models" ],
			"servicePaths" : [ "fixtures.codefirst.services" ],
			"authorizer"   : roleAuthorizer(),
			"onError"      : function( detail ){
				arrayAppend( variables.seenErrors, detail );
			},
			"loaders"      : {
				"makers" : function( keys, context ){
					arrayAppend( variables.loaderCalls, arrayToList( keys ) );
					var found = {};
					for( var key in keys ){
						if( key != 99 ){
							found[ key ] = { "name" : "Maker #key#" };
						}
					}
					return found;
				}
			}
		};
		variables.graphQLService = buildService( variables.settings );
	}

	function run(){
		describe( "Enums", function(){

			it( "declares the enum and accepts its values out and in", function(){
				var result = ask( variables.graphQLService, "{ widget( id: 1 ) { status } widgetsByStatus( status: PAUSED ) }" );
				var values = ask( variables.graphQLService, '{ __type( name: "Status" ) { enumValues { name } } }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data.widget.status ).toBe( "ACTIVE" );
				expect( result.data.widgetsByStatus ).toBe( "PAUSED by name" );
				expect( namesOf( values.data.__type.enumValues ) ).toBe( [ "ACTIVE", "PAUSED", "RETIRED" ] );
			} );

			it( "rejects a value the enum doesn't have", function(){
				var result = ask( variables.graphQLService, "{ widgetsByStatus( status: MELTED ) }" );

				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].extensions.classification ).toBe( "ValidationError" );
			} );

			it( "says how to refer to an enum when a property is typed as its class", function(){
				expect( function(){
					buildService( { "modelPaths" : [ "fixtures.codefirst.bad.enumtyped" ] } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "Paint\.colour is typed as the enum Colour" );
			} );

		} );

		describe( "Bean functions as fields", function(){

			it( "calls the function on the bean, with arguments and their defaults", function(){
				var result = ask( variables.graphQLService, '{ widget( id: 1 ) { slug under: slug( separator: "_" ) } }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data.widget.slug ).toBe( "widget-1" );
				expect( result.data.widget.under ).toBe( "widget_1" );
			} );

			it( "keeps them out of the input", function(){
				var result = ask( variables.graphQLService, '{ __type( name: "WidgetInput" ) { inputFields { name } } }' );
				var names  = namesOf( result.data.__type.inputFields );

				expect( names ).notToInclude( "slug" );
				expect( names ).notToInclude( "cost" );
				expect( names ).toInclude( "labels" );
			} );

			it( "keeps a write-only property out of the type", function(){
				var result = ask( variables.graphQLService, '{ __type( name: "Widget" ) { fields { name } } }' );

				expect( namesOf( result.data.__type.fields ) ).notToInclude( "labels" );
			} );

		} );

		describe( "Service functions", function(){

			it( "exposes an annotated function inherited from a parent class", function(){
				var result = ask( variables.graphQLService, "{ ping }" );

				expect( result.errors ).toBeEmpty();
				expect( result.data.ping ).toBe( "pong" );
			} );

			it( "declares an inherited function once when parent and child are both scanned", function(){
				var result = ask( buildService( { "servicePaths" : [ "fixtures.codefirst.inherit" ] } ), "{ ping extra }" );

				expect( result.errors ).toBeEmpty();
				expect( result.data.extra ).toBe( "extra" );
				expect( result.data.ping ).toBe( "pong from Child" );
			} );

			it( "gives a field to the child when it overrides the function, annotation and all", function(){
				var result = ask( buildService( { "servicePaths" : [ "fixtures.codefirst.override" ] } ), "{ ping who }" );

				expect( result.errors ).toBeEmpty();
				expect( result.data.ping ).toBe( "child" );
				expect( result.data.who ).toBe( "B_Child" );
			} );

			it( "refuses two unrelated classes that inherit the same field", function(){
				expect( function(){
					buildService( { "servicePaths" : [ "fixtures.codefirst.siblings" ] } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "Query\.ping is declared twice.*One\.ping.*Two\.ping" );
			} );

			it( "gives a null to a parameter with no default", function(){
				var result = ask( variables.graphQLService, '{ a: echoed( word: null ) b: echoed c: echoed( word: "hi" ) }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data.a ).toBe( "nothing" );
				expect( result.data.b ).toBe( "nothing" );
				expect( result.data.c ).toBe( "hi" );
			} );

			it( "refuses a null for an argument with a plain default, rather than quietly using the default", function(){
				var literal  = ask( variables.graphQLService, "{ widgets( limit: null ) { id } }" );
				var variable = ask(
					service        = variables.graphQLService,
					query          = "query( $limit: Float ){ widgets( limit: $limit ) { id } }",
					queryVariables = { "limit" : javaCast( "null", "" ) }
				);
				var leftOut  = ask( variables.graphQLService, "query( $limit: Float ){ widgets( limit: $limit ) { id } }" );

				expect( arrayLen( literal.errors ) ).toBe( 1 );
				expect( literal.errors[ 1 ].extensions.classification ).toBe( "ValidationError" );
				expect( arrayLen( variable.errors ) ).toBe( 1 );
				expect( leftOut.errors ).toBeEmpty();
				expect( arrayLen( leftOut.data.widgets ) ).toBe( 2 );
			} );

			it( "refuses a null for an argument whose default is an expression, and says why", function(){
				var given   = ask( variables.graphQLService, "{ tagged( tag: null ) ping }" );
				var leftOut = ask( variables.graphQLService, "{ tagged }" );

				expect( arrayLen( given.errors ) ).toBe( 1 );
				expect( given.errors[ 1 ].extensions.type ).toBe( "ColdboxGraphQL.NullArgument" );
				expect( given.errors[ 1 ].message ).toInclude( "tag was given as null" );
				expect( isNull( given.data.tagged ) ).toBeTrue();
				expect( given.data.ping ).toBe( "pong" );
				expect( leftOut.errors ).toBeEmpty();
				expect( leftOut.data.tagged ).toBe( "default" );
			} );

			it( "reports a service that can't be built as itself, not as a schema problem", function(){
				expect( function(){
					buildService( { "servicePaths" : [ "fixtures.codefirst.broken" ] } );
				} ).toThrow( regex = "Datasource shop not found" );
			} );

			it( "writes plain defaults, argument descriptions and deprecation into the schema", function(){
				var sdl = variables.graphQLService.getGeneratedSDL();

				expect( sdl ).toInclude( 'order: String! = "name"' );
				expect( sdl ).toInclude( "reverse: Boolean! = false" );
				expect( sdl ).toInclude( "widgetsByStatus(" );
				expect( sdl ).toInclude( "status: Status! = ACTIVE" );
				expect( sdl ).toInclude( "label( status: Status! = ACTIVE ): String" );
				expect( sdl ).toInclude( '"""Which state."""' );
				expect( sdl ).toInclude( '): String @deprecated( reason: "Use widgets." )' );
				expect( sdl ).toInclude( 'title: String @deprecated( reason: "Use name" )' );
			} );

			it( "applies those defaults when the query leaves the arguments out", function(){
				var result = ask( variables.graphQLService, "{ widgetsByStatus }" );

				expect( result.errors ).toBeEmpty();
				expect( result.data.widgetsByStatus ).toBe( "ACTIVE by name" );
			} );

			it( "takes a CFML boolean as a Boolean variable", function(){
				var result = ask(
					service        = variables.graphQLService,
					query          = "query( $r: Boolean! ){ widgetsByStatus( reverse: $r ) }",
					queryVariables = { "r" : true }
				);

				expect( result.errors ).toBeEmpty();
				expect( result.data.widgetsByStatus ).toBe( "ACTIVE by name, reversed" );
			} );

			it( "gives a date parameter a date", function(){
				var result = ask( variables.graphQLService, '{ soldSince( since: "2026-01-31T10:30:00+01:00" ) }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data.soldSince ).toBe( "2026-01-31T09:30:00Z" );
			} );

		} );

		describe( "Input beans", function(){

			it( "turns lists into beans, dates into dates, and tells null from left out", function(){
				var result = ask(
					service        = variables.graphQLService,
					query          = "mutation( $w: WidgetInput! ){ describeInput( input: $w ) }",
					queryVariables = { "w" : {
						"name"    : "N",
						"labels"  : [ { "label" : "a" } ],
						"related" : [ { "label" : "b" } ],
						"soldAt"  : "2026-01-31T09:30:00Z",
						"status"  : "PAUSED",
						"price"   : javaCast( "null", "" )
					} }
				);

				expect( result.errors ).toBeEmpty();
				expect( result.data.describeInput ).toBe( [
					"labels: Tag:a",
					"related: Tag:b",
					"soldAt: 2026-01-31T09:30:00Z",
					"status: PAUSED",
					"price: null",
					"price given: true",
					"stock given: false"
				] );
			} );

		} );

		describe( "Authorization", function(){

			it( "refuses a guarded field, and only that field", function(){
				var result = ask( variables.graphQLService, "{ secrets ping }" );

				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].message ).toBe( "Not authorized: Query.secrets" );
				expect( result.errors[ 1 ].extensions.type ).toBe( "ColdboxGraphQL.NotAuthorized" );
				expect( isNull( result.data.secrets ) ).toBeTrue();
				expect( result.data.ping ).toBe( "pong" );
			} );

			it( "takes the requirement from the class, the function's own instead, and a bean function's", function(){
				var result = ask(
					service = variables.graphQLService,
					query   = "{ secrets profile widget( id: 1 ) { cost } }",
					context = admin()
				);

				expect( result.data.secrets ).toBe( "the secrets" );
				expect( result.data.widget.cost ).toBe( 4.25 );
				expect( isNull( result.data.profile ) ).toBeTrue();
				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].path ).toBe( [ "profile" ] );
			} );

			it( "applies a parent class's requirement to a function exposed through a child", function(){
				var service = buildService( {
					"servicePaths" : [ "fixtures.codefirst.guarded" ],
					"authorizer"   : roleAuthorizer()
				} );
				var refused = ask( service, "{ vault }" );
				var allowed = ask( service = service, query = "{ vault }", context = admin() );

				expect( arrayLen( refused.errors ) ).toBe( 1 );
				expect( isNull( refused.data.vault ) ).toBeTrue();
				expect( allowed.data.vault ).toBe( "the vault" );
			} );

			it( "fails at construction when something is guarded and there's no authorizer", function(){
				var settings = duplicate( variables.settings );
				structDelete( settings, "authorizer" );

				expect( function(){
					buildService( settings );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "graphqlRequires.*authorizer" );
			} );

		} );

		describe( "Descriptions", function(){

			it( "survive a doc comment that ends in a quote or a backslash, or holds three quotes", function(){
				var service = buildService( {
					"modelPaths"   : [ "fixtures.codefirst.quotes" ],
					"servicePaths" : [ "fixtures.codefirst.override" ]
				} );
				var result = ask( service, '{ __type( name: "Quoted" ) { description fields { name description } } }' );
				var byName = {};
				for( var field in result.data.__type.fields ){
					byName[ field.name ] = trim( field.description );
				}

				expect( trim( result.data.__type.description ) ).toBe( 'Says "hi"' );
				expect( byName.path ).toBe( "Lives under C:\" );
				expect( byName.note ).toBe( 'Three """ in a row, then "end"' );
			} );

		} );

		describe( "Errors", function(){

			it( "gives the exception's own message, its type and the path", function(){
				var result = ask( service = variables.graphQLService, query = "mutation { fail }", context = admin() );

				expect( result.errors[ 1 ].message ).toBe( "None left" );
				expect( result.errors[ 1 ].path ).toBe( [ "fail" ] );
				expect( result.errors[ 1 ].extensions.type ).toBe( "Shop.OutOfStock" );
				expect( result.errors[ 1 ].extensions.classification ).toBe( "DataFetchingException" );
				expect( result.errors[ 1 ].locations[ 1 ].line ).toBe( 1 );
			} );

			it( "hands each error, with its exception, to onError", function(){
				arrayClear( variables.seenErrors );
				variables.graphQLService.execute( query = "mutation { fail }", context = admin() );

				expect( arrayLen( variables.seenErrors ) ).toBe( 1 );
				expect( variables.seenErrors[ 1 ].type ).toBe( "Shop.OutOfStock" );
				expect( variables.seenErrors[ 1 ].rawMessage ).toInclude( "None left" );
				expect( variables.seenErrors[ 1 ].exception.getMessage() ).toBe( "None left" );
			} );

		} );

		describe( "Batch loaders", function(){

			it( "asks the loader once for every key a level of the query needs, each key once", function(){
				arrayClear( variables.loaderCalls );
				var result = ask( variables.graphQLService, "{ fromMakers( makerIds: [ 3, 4, 3, 99 ] ) { madeBy { name } } }" );

				expect( result.errors ).toBeEmpty();
				expect( variables.loaderCalls ).toBe( [ "3,4,99" ] );
				expect( result.data.fromMakers[ 1 ].madeBy.name ).toBe( "Maker 3" );
				expect( result.data.fromMakers[ 3 ].madeBy.name ).toBe( "Maker 3" );
				expect( isNullAt( result.data.fromMakers[ 4 ], "madeBy" ) ).toBeTrue();
			} );

			it( "doesn't carry loaded values over to the next request", function(){
				arrayClear( variables.loaderCalls );
				variables.graphQLService.execute( "{ fromMakers( makerIds: [ 3 ] ) { madeBy { name } } }" );
				variables.graphQLService.execute( "{ fromMakers( makerIds: [ 3 ] ) { madeBy { name } } }" );

				expect( variables.loaderCalls ).toBe( [ "3", "3" ] );
			} );

		} );

		describe( "instanceFactory", function(){

			it( "is asked for services, resolvers and input beans, by kind", function(){
				var kinds    = { "service" : [], "resolver" : [], "input" : [] };
				var settings = duplicate( variables.settings );
				settings.schemaPaths         = [ "/fixtures/codefirst/schema" ];
				settings.resolverBasePackage = "fixtures.codefirst.resolvers";
				settings.instanceFactory     = function( classPath, meta, kind ){
					arrayAppend( kinds[ kind ], meta.simpleName );
					return createObject( "component", classPath );
				};

				var result = ask(
					service        = buildService( settings ),
					query          = "mutation( $w: WidgetInput! ){ saveWidget( input: $w ) } ",
					queryVariables = { "w" : { "name" : "Nut", "maker" : { "name" : "Bolt Co" } } }
				);
				var again = ask( buildService( settings ), "{ version widget( id: 2 ) { shelfCode } }" );
				arraySort( kinds.resolver, "text" );

				expect( result.errors ).toBeEmpty();
				expect( again.errors ).toBeEmpty();
				expect( kinds.service ).toInclude( "WidgetService" );
				expect( kinds.input ).toBe( [ "Widget", "Maker" ] );
				expect( kinds.resolver ).toBe( [ "QueryResolver", "WidgetResolver" ] );
			} );

		} );
	}

}
