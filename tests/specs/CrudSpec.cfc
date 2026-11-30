/**
 * @graphqlCrud: operations generated from a bean, carried out by the service it names,
 * over tests/resources/fixtures/crud.
 */
component extends="fixtures.SpecBase" appMapping="/tests/resources/App" {

	function beforeAll(){
		super.beforeAll();
		variables.graphQLService = buildService( {
			"modelPaths"   : [ "fixtures.crud.models" ],
			"servicePaths" : [ "fixtures.crud.services" ],
			"authorizer"   : roleAuthorizer()
		} );
	}

	function run(){
		describe( "@graphqlCrud", function(){

			it( "declares a field for each of get, list, save and delete the service has", function(){
				var sdl = variables.graphQLService.getGeneratedSDL();

				expect( sdl ).toInclude( "gizmo( id: ID! ): Gizmo" );
				expect( sdl ).toInclude( "gizmos: [Gizmo!]!" );
				expect( sdl ).toInclude( "saveGizmo( input: GizmoInput! ): Gizmo" );
				expect( sdl ).toInclude( "deleteGizmo( id: ID! ): Boolean" );
			} );

			it( "saves through the service, which receives the bean, then gets and lists what was saved", function(){
				var saved = ask( variables.graphQLService, 'mutation { saveGizmo( input: { name: "Sprocket" } ) { id name } }' );

				expect( saved.errors ).toBeEmpty();
				expect( saved.data.saveGizmo.name ).toBe( "Sprocket" );

				var found = ask(
					service        = variables.graphQLService,
					query          = "query( $id: ID! ){ gizmo( id: $id ) { name } gizmos { id } }",
					queryVariables = { "id" : saved.data.saveGizmo.id }
				);

				expect( found.errors ).toBeEmpty();
				expect( found.data.gizmo.name ).toBe( "Sprocket" );
				expect( namesOf( found.data.gizmos, "id" ) ).toInclude( saved.data.saveGizmo.id );
			} );

			it( "deletes through the service and answers with what it returned", function(){
				var id     = ask( variables.graphQLService, 'mutation { saveGizmo( input: { name: "Doomed" } ) { id } }' ).data.saveGizmo.id;
				var result = ask( variables.graphQLService, 'mutation { first: deleteGizmo( id: "#id#" ) again: deleteGizmo( id: "#id#" ) }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data.first ).toBeTrue();
				expect( result.data.again ).toBeFalse();
				var after = ask( variables.graphQLService, '{ gizmo( id: "#id#" ) { name } }' );
				expect( isNull( after.data.gizmo ) ).toBeTrue();
			} );

			it( "takes the names @graphqlCrudNames gives", function(){
				var result = ask( service = variables.graphQLService, query = "{ people { name } personById( id: 3 ) { id } }", context = admin() );

				expect( result.errors ).toBeEmpty();
				expect( result.data.people[ 1 ].name ).toBe( "Ada" );
				expect( result.data.personById.id ).toBe( "3" );
			} );

			it( "leaves out what the service has no function for, and save when the bean is no input", function(){
				var sdl = variables.graphQLService.getGeneratedSDL();

				expect( sdl ).notToInclude( "deletePerson" );
				expect( sdl ).notToInclude( "savePerson" );
			} );

			it( "guards a field with the service function's @graphqlRequires", function(){
				var result = ask( variables.graphQLService, "{ personById( id: 3 ) { id } }" );

				expect( isNull( result.data.personById ) ).toBeTrue();
				expect( result.errors[ 1 ].message ).toInclude( "Not authorized: Query.personById" );
			} );

			it( "declares list()'s limit and offset parameters as Int arguments", function(){
				expect( variables.graphQLService.getGeneratedSDL() ).toInclude( "parts( limit: Int! = 2, offset: Int ): [Part!]!" );
			} );

			it( "passes limit and offset to the service's list()", function(){
				var result = ask( variables.graphQLService, "{ parts( limit: 3, offset: 1 ) { id } }" );

				expect( result.errors ).toBeEmpty();
				expect( namesOf( result.data.parts, "id" ) ).toBe( [ "2", "3", "4" ] );
			} );

			it( "leaves list()'s own defaults in place when limit and offset are left out", function(){
				var result = ask( variables.graphQLService, "{ parts { id } }" );

				expect( result.errors ).toBeEmpty();
				expect( namesOf( result.data.parts, "id" ) ).toBe( [ "1", "2" ] );
			} );

			it( "fails at construction when two classes under servicePaths have the service's name", function(){
				expect( function(){
					buildService( {
						"modelPaths"   : [ "fixtures.crud.bad.ambiguous.models" ],
						"servicePaths" : [ "fixtures.crud.bad.ambiguous.a", "fixtures.crud.bad.ambiguous.b" ]
					} );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "Twin.*two classes.*ambiguous\.a\.TwinService.*ambiguous\.b\.TwinService" );
			} );

			it( "fails at construction when the service isn't under servicePaths", function(){
				expect( function(){
					buildService( { "modelPaths" : [ "fixtures.crud.bad.noservice" ], "servicePaths" : [ "fixtures.crud.services" ] } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "Orphan.*NoSuchService" );
			} );

			it( "fails at construction when the bean has no @graphqlId property", function(){
				expect( function(){
					buildService( { "modelPaths" : [ "fixtures.crud.bad.noid" ], "servicePaths" : [ "fixtures.crud.services" ] } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "Keyless.*graphqlId" );
			} );

			it( "fails at construction when a generated field is already a service's", function(){
				expect( function(){
					buildService( { "modelPaths" : [ "fixtures.crud.bad.clash" ], "servicePaths" : [ "fixtures.crud.bad.clash" ] } );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "Query\.gizmo is declared twice" );
			} );

		} );
	}

}
