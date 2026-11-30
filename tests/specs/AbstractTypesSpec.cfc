/**
 * Interfaces and unions: hand-written in SDL, implemented by generated and hand-written
 * types, with the concrete type worked out per value.
 */
component extends="fixtures.SpecBase" appMapping="/tests/resources/App" {

	function beforeAll(){
		super.beforeAll();
		variables.settings = {
			"schemaPaths"         : [ "/fixtures/abstract/schema" ],
			"modelPaths"          : [ "fixtures.abstract.models" ],
			"servicePaths"        : [ "fixtures.abstract.services" ],
			"resolverBasePackage" : "fixtures.abstract.resolvers"
		};
		variables.graphQLService = buildService( variables.settings );
	}

	function run(){
		describe( "Interfaces and unions", function(){

			it( "resolves a union member from a bean's class, a renamed type included, and from __typename", function(){
				var result = ask( variables.graphQLService, "{ search { __typename ... on Book { pages } ... on Film { stars } ... on Song { seconds } } }" );

				expect( result.errors ).toBeEmpty();
				expect( namesOf( result.data.search, "__typename" ) ).toBe( [ "Book", "Film", "Song" ] );
				expect( result.data.search[ 1 ].pages ).toBe( 600 );
				expect( result.data.search[ 2 ].stars ).toBe( 5 );
				expect( result.data.search[ 3 ].seconds ).toBe( 140 );
			} );

			it( "generates `implements` and reads the interface's fields off each type", function(){
				var result = ask( variables.graphQLService, "{ everything { name } }" );

				expect( variables.graphQLService.getGeneratedSDL() ).toInclude( "type Book implements Named {" );
				expect( variables.graphQLService.getGeneratedSDL() ).toInclude( "type Film implements Named & Rated {" );
				expect( result.errors ).toBeEmpty();
				expect( namesOf( result.data.everything ) ).toBe( [ "Dune", "Alien", "Help" ] );
			} );

			it( "asks {Interface}Resolver.resolveType() when there is one, and reports a type it can't place", function(){
				var result = ask( variables.graphQLService, "{ rated { __typename stars } }" );

				expect( result.data.rated[ 1 ].__typename ).toBe( "Film" );
				expect( result.data.rated[ 1 ].stars ).toBe( 3 );
				expect( arrayIsDefined( result.data.rated, 2 ) ).toBeFalse();
				expect( arrayLen( result.errors ) ).toBe( 1 );
			} );

			it( "resolves types correctly when the first requests arrive together", function(){
				var answers = answersFromThreads( buildService( variables.settings ), 12 );

				for( var answer in answers ){
					expect( answer ).toBe( "Film" );
				}
			} );

			it( "reports a struct with no __typename as an error on that field", function(){
				var result = ask( variables.graphQLService, "{ untyped { name } }" );

				expect( isNull( result.data.untyped ) ).toBeTrue();
				expect( arrayLen( result.errors ) ).toBe( 1 );
			} );

		} );
	}

	/**
	 * The first type each of `count` threads resolves, all asking at once of one new service.
	 * ACF runs a parallel arrayMap() without the app's mappings, and Lucee's cfthread started
	 * under a spec's closure finishes without running its body: each engine gets the one that
	 * works there.
	 */
	private array function answersFromThreads( required any service, required numeric count ){
		variables.concurrentService = arguments.service;
		if( !findNoCase( "ColdFusion", server.coldfusion.productName ) ){
			var requests = [];
			for( var i = 1; i <= arguments.count; i++ ){
				arrayAppend( requests, i );
			}
			return arrayMap( requests, function( i ){
				var result = deserializeJSON( serializeJSON( variables.concurrentService.execute( "{ rated { __typename } }" ) ) );
				return result.data.rated[ 1 ].__typename;
			}, true, arguments.count );
		}
		var threadNames = [];
		for( var i = 1; i <= arguments.count; i++ ){
			arrayAppend( threadNames, "abstract_#i#_#replace( createUUID(), "-", "", "all" )#" );
		}
		for( var threadName in threadNames ){
			thread name="#threadName#" action="run" {
				var result   = deserializeJSON( serializeJSON( variables.concurrentService.execute( "{ rated { __typename } }" ) ) );
				thread.answer = result.data.rated[ 1 ].__typename;
			}
		}
		thread action="join" name="#arrayToList( threadNames )#" timeout="60000";

		var answers = [];
		for( var threadName in threadNames ){
			var finished = cfthread[ threadName ];
			arrayAppend( answers, structKeyExists( finished, "answer" ) ? finished.answer : ( structKeyExists( finished, "error" ) ? finished.error.message : "no answer, thread " & finished.status ) );
		}
		return answers;
	}

}
