/**
 * One custom scalar's conversions, wrapped as a graphql.schema.Coercing via
 * createDynamicProxy. `handlers` is { serialize, parseValue, parseLiteral? } of closures
 * taking the one value; parseLiteral defaults to parseValue, given the literal as a plain
 * value.
 *
 * graphql-java calls the Coercing methods with extra arguments (context, locale); the value
 * is always the first, and the rest are ignored here.
 *
 * Whatever a handler throws is rethrown as graphql-java's own Coercing*Exception: that is
 * what turns bad input into an entry in errors instead of a failed request.
 */
component {

	variables.scalarName = "";
	variables.handlers   = {};
	variables.javaClass  = "";

	function init( required string scalarName, required struct handlers, required any javaClass ){
		variables.scalarName = arguments.scalarName;
		variables.handlers   = arguments.handlers;
		variables.javaClass  = arguments.javaClass;
		return this;
	}

	any function serialize( any dataFetcherResult ){
		return convert( variables.handlers.serialize, isNull( arguments.dataFetcherResult ) ? javaCast( "null", "" ) : arguments.dataFetcherResult, "graphql.schema.CoercingSerializeException" );
	}

	any function parseValue( any input ){
		return convert( variables.handlers.parseValue, isNull( arguments.input ) ? javaCast( "null", "" ) : arguments.input, "graphql.schema.CoercingParseValueException" );
	}

	any function parseLiteral( any input ){
		var handler = variables.handlers.parseLiteral ?: variables.handlers.parseValue;
		var coercer = this;
		// plainValueOf() inside convert(), so a literal it refuses is an entry in errors too
		return convert(
			function( literal ){
				var plain = isNull( literal ) ? javaCast( "null", "" ) : coercer.plainValueOf( literal );
				return isNull( plain ) ? handler( javaCast( "null", "" ) ) : handler( plain );
			},
			isNull( arguments.input ) ? javaCast( "null", "" ) : arguments.input,
			"graphql.schema.CoercingParseLiteralException"
		);
	}

	private any function convert( required any handler, any value, required string exceptionClass ){
		try{
			var converted = isNull( arguments.value ) ? arguments.handler( javaCast( "null", "" ) ) : arguments.handler( arguments.value );
		} catch( any e ){
			throw( object = variables.javaClass.create( arguments.exceptionClass ).init( "#variables.scalarName#: #e.message#" ) );
		}
		return isNull( converted ) ? javaCast( "null", "" ) : converted;
	}

	any function plainValueOf( any literal ){
		if( isNull( arguments.literal ) ){
			return javaCast( "null", "" );
		}
		switch( arguments.literal.getClass().getName() ){
			case "graphql.language.NullValue":
				return javaCast( "null", "" );
			case "graphql.language.BooleanValue":
				return arguments.literal.isValue();
			case "graphql.language.StringValue":
			case "graphql.language.IntValue":
			case "graphql.language.FloatValue":
				return arguments.literal.getValue();
			case "graphql.language.EnumValue":
				return arguments.literal.getName();
		}
		throw( message = "a list or object literal isn't supported; pass it as a variable" );
	}

}
