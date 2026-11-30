/**
 * Scalars the module supplies when a schema declares them and neither settings.scalars nor
 * customScalarProvider does: DateTime (an ISO-8601 instant, always written in UTC) and Long.
 */
component {

	variables.dateClass   = createObject( "java", "java.lang.Class" ).forName( "java.util.Date" );
	variables.textClass   = createObject( "java", "java.lang.Class" ).forName( "java.lang.CharSequence" );
	variables.instantType = createObject( "java", "java.lang.Class" ).forName( "java.time.Instant" );
	variables.temporal    = [
		createObject( "java", "java.lang.Class" ).forName( "java.time.OffsetDateTime" ),
		createObject( "java", "java.lang.Class" ).forName( "java.time.ZonedDateTime" )
	];

	struct function handlersFor( required string scalarName ){
		var scalars = this;
		switch( arguments.scalarName ){
			case "DateTime":
				return {
					"serialize"  : function( value ){ return scalars.instantOf( value ).toString(); },
					"parseValue" : function( value ){ return scalars.instantOf( value ).toString(); }
				};
			case "Long":
				return {
					"serialize"  : function( value ){ return scalars.longOf( value ); },
					"parseValue" : function( value ){ return scalars.longOf( value ); }
				};
		}
		return {};
	}

	any function instantOf( any value ){
		if( isNull( arguments.value ) ){
			throw( message = "expected a date, got null" );
		}
		if( variables.instantType.isInstance( arguments.value ) ){
			return arguments.value;
		}
		if( variables.dateClass.isInstance( arguments.value ) || variables.temporal[ 1 ].isInstance( arguments.value ) || variables.temporal[ 2 ].isInstance( arguments.value ) ){
			return arguments.value.toInstant();
		}
		// a BoxLang date passes isSimpleValue(), so text is told apart by its Java class
		if( variables.textClass.isInstance( arguments.value ) ){
			try{
				return createObject( "java", "java.time.OffsetDateTime" ).parse( trim( arguments.value ) ).toInstant();
			} catch( any e ){
				throw( message = "'#arguments.value#' isn't an ISO-8601 date and time with an offset, such as 2026-01-31T09:30:00Z" );
			}
		}
		// BoxLang's own date type
		try{
			return arguments.value.toInstant();
		} catch( any e ){
			throw( message = "can't read a date from a #arguments.value.getClass().getSimpleName()#" );
		}
	}

	/** Lucee's toString() of a Long or BigInteger goes through a double; Java's own doesn't. */
	private string function exactText( required any value ){
		return isSimpleValue( arguments.value ) && !isNumeric( arguments.value )
			? arguments.value
			: createObject( "java", "java.util.Objects" ).toString( arguments.value );
	}

	any function longOf( any value ){
		if( isNull( arguments.value ) ){
			throw( message = "expected a whole number, got null" );
		}
		try{
			return createObject( "java", "java.math.BigDecimal" ).init( trim( exactText( arguments.value ) ) ).longValueExact();
		} catch( any e ){
			throw( message = "'#exactText( arguments.value )#' isn't a whole number that fits in 64 bits" );
		}
	}

}
