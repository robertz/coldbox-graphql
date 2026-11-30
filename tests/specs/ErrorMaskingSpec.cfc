/**
 * settings.maskErrors: what a client is told when a resolver or service function throws.
 * Over the code-first fixtures, whose AdminService.fail() throws Shop.OutOfStock "None left".
 */
component extends="fixtures.SpecBase" appMapping="/tests/resources/App" {

	function run(){
		describe( "maskErrors", function(){

			it( "replaces a thrown exception's message and leaves its type out", function(){
				var error = ask( service = serviceWith( { "maskErrors" : true } ), query = "mutation { fail }", context = admin() ).errors[ 1 ];

				expect( error.message ).toBe( "Internal server error" );
				expect( error.path ).toBe( [ "fail" ] );
				expect( structKeyExists( error.extensions, "type" ) ).toBeFalse();
				expect( error.extensions.classification ).toBe( "DataFetchingException" );
			} );

			it( "still hands onError the real message and exception", function(){
				var seen = [];
				serviceWith( { "maskErrors" : true, "onError" : function( detail ){ arrayAppend( seen, detail ); } } )
					.execute( query = "mutation { fail }", context = admin() );

				expect( seen[ 1 ].message ).toBe( "None left" );
				expect( seen[ 1 ].type ).toBe( "Shop.OutOfStock" );
				expect( seen[ 1 ].exception.getMessage() ).toBe( "None left" );
			} );

			it( "leaves the module's own refusals as they are", function(){
				var error = ask( serviceWith( { "maskErrors" : true } ), "{ secrets }" ).errors[ 1 ];

				expect( error.message ).toBe( "Not authorized: Query.secrets" );
				expect( error.extensions.type ).toBe( "ColdboxGraphQL.NotAuthorized" );
			} );

			it( "leaves a query's own mistakes as they are", function(){
				var error = ask( serviceWith( { "maskErrors" : true } ), "{ noSuchField }" ).errors[ 1 ];

				expect( error.message ).toInclude( "noSuchField" );
			} );

			it( "uses what a function returns as the message, and keeps the type", function(){
				var error = ask(
					service = serviceWith( { "maskErrors" : function( detail ){ return "Sorry: " & detail.message; } } ),
					query   = "mutation { fail }",
					context = admin()
				).errors[ 1 ];

				expect( error.message ).toBe( "Sorry: None left" );
				expect( error.extensions.type ).toBe( "Shop.OutOfStock" );
			} );

			it( "fails at construction time when it is neither a boolean nor a function", function(){
				expect( function(){
					serviceWith( { "maskErrors" : "quietly" } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException" );
			} );

		} );
	}

	private any function serviceWith( required struct extra ){
		var settings = {
			"modelPaths"   : [ "fixtures.codefirst.models" ],
			"servicePaths" : [ "fixtures.codefirst.services" ],
			"authorizer"   : roleAuthorizer(),
			"loaders"      : { "makers" : function( keys, context ){ return {}; } }
		};
		structAppend( settings, arguments.extra );
		return buildService( settings );
	}

}
