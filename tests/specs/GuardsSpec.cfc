/**
 * @graphqlRequires on a bean's properties and on hand-written resolvers, over
 * tests/resources/fixtures/guards. (On service and bean functions: CodeFirstFeaturesSpec.)
 */
component extends="fixtures.SpecBase" appMapping="/tests/resources/App" {

	function beforeAll(){
		super.beforeAll();
		// appended through variables: ACF copies an array assigned to a local
		variables.asked = [];
		variables.settings = {
			"schemaPaths"         : [ "/fixtures/guards/schema.graphqls" ],
			"modelPaths"          : [ "fixtures.guards.models" ],
			"resolverBasePackage" : "fixtures.guards.resolvers",
			"authorizer"          : function( requirement, context, info ){
				arrayAppend( variables.asked, info.type & "." & info.field & ":" & requirement );
				return isStruct( context ) && arrayFindNoCase( context.roles ?: [], requirement ) > 0;
			}
		};
		variables.graphQLService = buildService( variables.settings );
	}

	function run(){
		describe( "@graphqlRequires on a property", function(){

			it( "refuses the property, and only that one", function(){
				var result = ask( variables.graphQLService, "{ account { owner balance } }" );

				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].message ).toBe( "Not authorized: Account.balance" );
				expect( result.errors[ 1 ].extensions.type ).toBe( "ColdboxGraphQL.NotAuthorized" );
				expect( result.data.account.owner ).toBe( "rob" );
				expect( isNull( result.data.account.balance ) ).toBeTrue();
			} );

			it( "lets the property through when the authorizer says so", function(){
				var result = ask( service = variables.graphQLService, query = "{ account { balance } }", context = admin() );

				expect( result.errors ).toBeEmpty();
				expect( result.data.account.balance ).toBe( 12.5 );
			} );

			it( "takes the class's requirement, and the property's own instead", function(){
				var result = ask( service = variables.graphQLService, query = "{ payroll { total period } }", context = admin() );

				expect( result.data.payroll.total ).toBe( 900 );
				expect( isNull( result.data.payroll.period ) ).toBeTrue();
				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].path ).toBe( [ "payroll", "period" ] );
			} );

		} );

		describe( "@graphqlRequires on a hand-written resolver", function(){

			it( "refuses a guarded method without calling it, and leaves the others alone", function(){
				var result = ask( variables.graphQLService, "{ open locked }" );

				expect( result.data.open ).toBe( "come in" );
				expect( isNull( result.data.locked ) ).toBeTrue();
				expect( result.errors[ 1 ].message ).toBe( "Not authorized: Query.locked" );
			} );

			it( "tells the authorizer the requirement, the context and the field", function(){
				arrayClear( variables.asked );
				var result = ask( service = variables.graphQLService, query = "{ locked }", context = admin() );

				expect( result.data.locked ).toBe( "the safe" );
				expect( variables.asked ).toBe( [ "Query.locked:admin" ] );
			} );

			it( "applies the resolver class's requirement to its methods, not to fields read off the parent", function(){
				var result = ask( variables.graphQLService, "{ staff { name salary } }" );

				expect( result.data.staff.name ).toBe( "Sam" );
				expect( isNull( result.data.staff.salary ) ).toBeTrue();
				expect( result.errors[ 1 ].message ).toBe( "Not authorized: Staff.salary" );
			} );

		} );

		describe( "The context given to execute()", function(){

			it( "reaches a hand-written resolver and a loader", function(){
				var settings = duplicate( variables.settings );
				settings.loaders = { "names" : function( keys, context ){ return [ "loaded for " & context.name ]; } };
				var result = ask( service = buildService( settings ), query = "{ whoami viaLoader }", context = { "name" : "rob" } );

				expect( result.errors ).toBeEmpty();
				expect( result.data.whoami ).toBe( "rob" );
				expect( result.data.viaLoader ).toBe( "loaded for rob" );
			} );

			it( "is still graphql-java's deprecated context too, for resolvers that read env.getContext()", function(){
				var result = ask( service = variables.graphQLService, query = "{ legacy }", context = { "name" : "rob" } );

				expect( result.errors ).toBeEmpty();
				expect( result.data.legacy ).toBeTrue();
			} );

		} );

		describe( "Guards without an authorizer", function(){

			it( "fail at construction for a guarded property", function(){
				var settings = duplicate( variables.settings );
				structDelete( settings, "authorizer" );
				settings.resolverBasePackage = "resolvers";

				expect( function(){
					buildService( settings );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "balance.*graphqlRequires.*authorizer" );
			} );

			it( "fail at construction for a guarded resolver", function(){
				expect( function(){
					buildService( {
						"schemaPaths"         : [ "/fixtures/guards/schema.graphqls", "/fixtures/guards/types.graphqls" ],
						"resolverBasePackage" : "fixtures.guards.resolvers"
					} );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "QueryResolver.*graphqlRequires.*authorizer" );
			} );

		} );
	}

}
