/**
 * handle() and parseRequest(): a GraphQL-over-HTTP request body, as a struct or as JSON text,
 * in; the response struct out. Over the harness app's own schema and resolvers.
 */
component extends="fixtures.SpecBase" appMapping="/tests/resources/App" {

	function beforeAll(){
		super.beforeAll();
		variables.graphQLService = getWireBox().getInstance( "GraphQLService@coldbox-graphql" );
	}

	function run(){
		describe( "handle()", function(){

			it( "runs a decoded body's query, variables and operationName", function(){
				var result = plain( variables.graphQLService.handle( {
					"query"         : "query Version { meta { version } } query One( $id: ID! ){ widget( id: $id ) { id } }",
					"variables"     : { "id" : "7" },
					"operationName" : "One"
				} ) );

				expect( result.errors ).toBeEmpty();
				expect( result.data.widget.id ).toBe( "7" );
			} );

			it( "takes the body as JSON text, null variables included", function(){
				var result = plain( variables.graphQLService.handle( '{ "query" : "{ meta { version } }", "variables" : null, "operationName" : null }' ) );

				expect( result.errors ).toBeEmpty();
				expect( result.data.meta.version ).toBe( "1.0.0" );
			} );

			it( "passes its second argument to resolvers as context", function(){
				var service = buildService( {
					"servicePaths" : [ "fixtures.codefirst.guarded" ],
					"authorizer"   : roleAuthorizer()
				} );

				expect( plain( service.handle( { "query" : "{ vault }" }, admin() ) ).data.vault ).toBe( "the vault" );
			} );

			it( "answers a body with no query with an error, not an exception", function(){
				var result = plain( variables.graphQLService.handle( { "variables" : {} } ) );

				expect( isNull( result.data ) ).toBeTrue();
				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].message ).toInclude( "query" );
			} );

			it( "answers text that isn't JSON with an error", function(){
				var result = plain( variables.graphQLService.handle( "{ meta { version } }" ) );

				expect( isNull( result.data ) ).toBeTrue();
				expect( result.errors[ 1 ].message ).toInclude( "JSON" );
			} );

			it( "answers variables that aren't an object with an error", function(){
				var result = plain( variables.graphQLService.handle( { "query" : "{ meta { version } }", "variables" : "id=7" } ) );

				expect( isNull( result.data ) ).toBeTrue();
				expect( result.errors[ 1 ].message ).toInclude( "variables" );
			} );

			it( "answers variables given as false or 0 with an error too", function(){
				var asFalse = plain( variables.graphQLService.handle( '{ "query" : "{ meta { version } }", "variables" : false }' ) );
				var asZero  = plain( variables.graphQLService.handle( '{ "query" : "{ meta { version } }", "variables" : 0 }' ) );

				expect( asFalse.errors[ 1 ].message ).toInclude( "variables" );
				expect( asZero.errors[ 1 ].message ).toInclude( "variables" );
			} );

			it( "answers an empty body as one with no query", function(){
				var result = plain( variables.graphQLService.handle( "  " ) );

				expect( isNull( result.data ) ).toBeTrue();
				expect( result.errors[ 1 ].message ).toBe( "Missing required 'query' field." );
			} );

		} );
	}

}
