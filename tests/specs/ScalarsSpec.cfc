/**
 * Custom scalars end-to-end: the module's own DateTime and Long, and ones supplied through
 * settings.scalars.
 */
component extends="fixtures.SpecBase" appMapping="/tests/resources/App" {

	function beforeAll(){
		super.beforeAll();
		variables.settings = {
			"schemaPaths"         : [ "/fixtures/scalars/schema.graphqls" ],
			"resolverBasePackage" : "fixtures.scalars.resolvers",
			"scalars"             : {
				"Day" : {
					"serialize"  : function( value ){ return toString( value ); },
					"parseValue" : function( value ){ return createObject( "java", "java.time.LocalDate" ).parse( value ); }
				},
				"Upper" : {
					"serialize"  : function( value ){ return ucase( value ); },
					"parseValue" : function( value ){
						if( !len( value ) ){
							throw( message = "a word is required" );
						}
						return ucase( value );
					}
				}
			}
		};
		variables.graphQLService = buildService( variables.settings );
	}

	function run(){
		describe( "Custom scalars", function(){

			it( "writes DateTime as a UTC instant, whatever kind of date the resolver returned", function(){
				var result = ask( variables.graphQLService, "{ stamp { fromInstant fromDate fromCFML fromString } }" );

				expect( result.errors ).toBeEmpty();
				expect( result.data.stamp.fromInstant ).toBe( "2026-01-31T09:30:00Z" );
				expect( result.data.stamp.fromDate ).toBe( "2026-01-31T09:30:00Z" );
				expect( result.data.stamp.fromCFML ).toBe( "2026-01-31T09:30:00Z" );
				expect( result.data.stamp.fromString ).toBe( "2026-01-31T09:30:00Z" );
			} );

			it( "reports a value that isn't a date as an error, not an exception", function(){
				var raw    = variables.graphQLService.execute( "{ stamp { notADate big } }" );
				var result = plain( raw );

				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].message ).toInclude( "DateTime" );
				// on Lucee, whose dynamic proxy wraps what the conversion throws, the whole request fails instead
				if( structKeyExists( server, "boxlang" ) ){
					expect( isNull( result.data.stamp.notADate ) ).toBeTrue();
					expect( javaText( raw.data.get( "stamp" ).get( "big" ) ) ).toBe( "9007199254740993" );
				}
			} );

			it( "masks a value a scalar can't write under maskErrors, and still hands onError all of it", function(){
				var settings = duplicate( variables.settings );
				variables.seen = [];
				settings.maskErrors = true;
				settings.onError    = function( detail ){
					arrayAppend( variables.seen, detail );
				};
				var result = ask( buildService( settings ), "{ stamp { notADate } }" );

				expect( arrayLen( result.errors ) ).toBe( 1 );
				expect( result.errors[ 1 ].message ).toBe( "Internal server error" );
				expect( arrayLen( variables.seen ) ).toBe( 1 );
				expect( variables.seen[ 1 ].message ).toInclude( "DateTime" );
				expect( structKeyExists( variables.seen[ 1 ], "exception" ) ).toBeTrue();
			} );

			it( "leaves a bad input value's message alone under maskErrors", function(){
				var settings = duplicate( variables.settings );
				settings.maskErrors = true;
				var result = ask( buildService( settings ), '{ echoDate( at: "tomorrow" ) }' );

				expect( result.errors[ 1 ].message ).toInclude( "tomorrow" );
			} );

			it( "reads DateTime from a literal and from a variable", function(){
				var literal  = ask( variables.graphQLService, '{ echoDate( at: "2026-01-31T10:30:00+01:00" ) }' );
				var variable = ask(
					service        = variables.graphQLService,
					query          = "query( $at: DateTime! ){ echoDate( at: $at ) }",
					queryVariables = { "at" : "2026-01-31T10:30:00+01:00" }
				);

				expect( literal.errors ).toBeEmpty();
				expect( literal.data.echoDate ).toBe( "2026-01-31T09:30:00Z" );
				expect( variable.errors ).toBeEmpty();
				expect( variable.data.echoDate ).toBe( "2026-01-31T09:30:00Z" );
			} );

			it( "rejects a DateTime literal or variable that isn't one", function(){
				var literal  = ask( variables.graphQLService, '{ echoDate( at: "tomorrow" ) }' );
				var variable = ask(
					service        = variables.graphQLService,
					query          = "query( $at: DateTime! ){ echoDate( at: $at ) }",
					queryVariables = { "at" : "tomorrow" }
				);

				expect( arrayLen( literal.errors ) ).toBe( 1 );
				expect( arrayLen( variable.errors ) ).toBe( 1 );
			} );

			it( "keeps a Long whole beyond 32 bits, from a literal and a variable", function(){
				var literal  = variables.graphQLService.execute( "{ echoLong( n: 9007199254740993 ) }" );
				var variable = variables.graphQLService.execute(
					query          = "query( $n: Long! ){ echoLong( n: $n ) }",
					queryVariables = { "n" : "5000000000" }
				);
				var fraction = ask( variables.graphQLService, "{ echoLong( n: 1.5 ) }" );

				expect( literal.errors ).toBeEmpty();
				expect( javaText( literal.data.get( "echoLong" ) ) ).toBe( "9007199254740993" );
				expect( variable.errors ).toBeEmpty();
				expect( javaText( variable.data.get( "echoLong" ) ) ).toBe( "5000000000" );
				expect( arrayLen( fraction.errors ) ).toBe( 1 );
			} );

			it( "uses the conversions given in settings.scalars", function(){
				var result  = ask( variables.graphQLService, '{ shout( word: "hey" ) stamp { word } }' );
				var invalid = ask( variables.graphQLService, '{ shout( word: "" ) }' );

				expect( result.errors ).toBeEmpty();
				expect( result.data.shout ).toBe( "HEY" );
				expect( result.data.stamp.word ).toBe( "QUIET" );
				expect( arrayLen( invalid.errors ) ).toBe( 1 );
				expect( invalid.errors[ 1 ].message ).toInclude( "a word is required" );
			} );

			it( "prefers parseLiteral for a value written in the query, and refuses a list literal", function(){
				var settings = duplicate( variables.settings );
				settings.scalars.Upper.parseLiteral = function( value ){ return "literal " & value; };
				var service = buildService( settings );

				var literal  = ask( service, '{ shout( word: "hey" ) }' );
				var variable = ask( service = service, query = "query( $w: Upper! ){ shout( word: $w ) }", queryVariables = { "w" : "hey" } );
				var list     = ask( service, '{ shout( word: [ "a" ] ) }' );

				expect( literal.data.shout ).toBe( "LITERAL HEY" );
				expect( variable.data.shout ).toBe( "HEY" );
				expect( arrayLen( list.errors ) ).toBe( 1 );
			} );

			it( "hands a resolver what parseValue returned, not a copy flattened through JSON", function(){
				var literal = ask( variables.graphQLService, '{ dayClass( day: "2026-01-31" ) }' );
				var nested  = ask(
					service        = variables.graphQLService,
					query          = 'query( $f: DayFilter ){ wordClass( word: "x", filter: $f ) }',
					queryVariables = { "f" : { "days" : [ "2026-01-31", "2026-02-01" ] } }
				);

				expect( literal.errors ).toBeEmpty();
				expect( literal.data.dayClass ).toBe( "java.time.LocalDate SATURDAY" );
				expect( nested.errors ).toBeEmpty();
				expect( nested.data.wordClass ).toBe( "LocalDate,LocalDate" );
			} );

			it( "fails at construction when the schema declares a scalar with no conversions", function(){
				var withoutUpper = duplicate( variables.settings );
				structDelete( withoutUpper.scalars, "Upper" );

				expect( function(){
					buildService( withoutUpper );
				} ).toThrow( type = "ColdboxGraphQL.ConfigurationException", regex = "Upper" );
			} );

		} );
	}

	/** A number as Java writes it: CFML's own conversions go through a double. */
	private string function javaText( required any value ){
		return createObject( "java", "java.util.Objects" ).toString( arguments.value );
	}

}
