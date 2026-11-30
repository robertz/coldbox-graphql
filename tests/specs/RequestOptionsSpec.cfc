/**
 * operationName, and the settings that bound what a client may ask: maxQueryDepth,
 * maxQueryComplexity and enableIntrospection. Over the harness app's own schema and resolvers.
 */
component extends="fixtures.SpecBase" appMapping="/tests/resources/App" {

	function run(){
		describe( "operationName", function(){

			it( "runs the named operation of a document that holds several", function(){
				var result = ask(
					service       = serviceWith( {} ),
					query         = 'query First { meta { version } } query Second { widget(id: "1") { name } }',
					operationName = "Second"
				);

				expect( result.errors ).toBeEmpty();
				expect( result.data.widget.name ).toBe( "Test Widget" );
				expect( structKeyExists( result.data, "meta" ) ).toBeFalse();
			} );

		} );

		describe( "maxQueryDepth", function(){

			it( "refuses a query nested deeper than the limit", function(){
				var result = ask( serviceWith( { "maxQueryDepth" : 1 } ), '{ widget(id: "1") { name } }' );

				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].message ).toInclude( "depth" );
			} );

			it( "lets through a query at the limit", function(){
				var result = ask( serviceWith( { "maxQueryDepth" : 2 } ), '{ widget(id: "1") { name } }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data.widget.name ).toBe( "Test Widget" );
			} );

			it( "fails at construction time when it isn't a whole number above zero", function(){
				expect( function(){
					serviceWith( { "maxQueryDepth" : "deep" } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException" );
				expect( function(){
					serviceWith( { "maxQueryDepth" : 0 } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException" );
			} );

		} );

		describe( "maxQueryComplexity", function(){

			it( "refuses a query asking for more fields than the limit", function(){
				var result = ask( serviceWith( { "maxQueryComplexity" : 2 } ), '{ widget(id: "1") { id name description } }' );

				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].message ).toInclude( "complexity" );
			} );

			it( "lets through a query at the limit", function(){
				var result = ask( serviceWith( { "maxQueryComplexity" : 2 } ), '{ widget(id: "1") { name } }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data.widget.name ).toBe( "Test Widget" );
			} );

			it( "applies alongside maxQueryDepth", function(){
				var service = serviceWith( { "maxQueryDepth" : 1, "maxQueryComplexity" : 2 } );

				expect( ask( service, '{ widget(id: "1") { name } }' ).errors[ 1 ].message ).toInclude( "depth" );
				expect( ask( service, "{ __typename }" ).errors ).toBeEmpty();
			} );

			it( "fails at construction time when it isn't a whole number above zero", function(){
				expect( function(){
					serviceWith( { "maxQueryComplexity" : 1.5 } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException" );
			} );

		} );

		describe( "enableIntrospection", function(){

			it( "is available by default", function(){
				var result = ask( serviceWith( {} ), "{ __schema { queryType { name } } }" );

				expect( result.errors ).toBeEmpty();
				expect( result.data[ "__schema" ].queryType.name ).toBe( "Query" );
			} );

			it( "is refused when set to false", function(){
				var result = ask( serviceWith( { "enableIntrospection" : false } ), "{ __schema { queryType { name } } }" );

				expect( arrayLen( result.errors ) ).toBeGT( 0 );
			} );

			it( "leaves ordinary queries and __typename alone when set to false", function(){
				var result = ask( serviceWith( { "enableIntrospection" : false } ), '{ __typename widget(id: "1") { name } }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data[ "__typename" ] ).toBe( "Query" );
				expect( result.data.widget.name ).toBe( "Test Widget" );
			} );

			it( "takes 0 as false, as CFML does", function(){
				var result = ask( serviceWith( { "enableIntrospection" : 0 } ), "{ __schema { queryType { name } } }" );

				expect( arrayLen( result.errors ) ).toBeGT( 0 );
			} );

			it( "fails at construction time when it isn't a boolean", function(){
				expect( function(){
					serviceWith( { "enableIntrospection" : "sometimes" } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException" );
			} );

		} );
	}

	private any function serviceWith( required struct extra ){
		var settings = {
			"schemaPaths"         : [ expandPath( "/fixtures/../test-schema.graphqls" ) ],
			"resolverBasePackage" : "resolvers"
		};
		structAppend( settings, arguments.extra );
		return buildService( settings );
	}

}
