component {

	any function stamp(){
		return {
			"fromInstant" : createObject( "java", "java.time.Instant" ).parse( "2026-01-31T09:30:00Z" ),
			"fromDate"    : createObject( "java", "java.util.Date" ).init( javaCast( "long", 1769851800000 ) ),
			"fromCFML"    : parseDateTime( "2026-01-31T09:30:00Z" ),
			"fromString"  : "2026-01-31T10:30:00+01:00",
			"notADate"    : "yesterday",
			"big"         : "9007199254740993",
			"word"        : "quiet"
		};
	}

	any function echoDate( any source, required struct args ){
		return arguments.args.at;
	}

	any function echoLong( any source, required struct args ){
		return arguments.args.n;
	}

	any function dayClass( any source, required struct args ){
		return arguments.args.day.getClass().getName() & " " & arguments.args.day.getDayOfWeek().toString();
	}

	any function wordClass( any source, required struct args ){
		var names = [];
		for( var day in arguments.args.filter.days ){
			arrayAppend( names, day.getClass().getSimpleName() );
		}
		return arrayToList( names );
	}

	any function shout( any source, required struct args ){
		return arguments.args.word;
	}

}
