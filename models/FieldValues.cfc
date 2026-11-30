/**
 * Adjusts what a fetcher returns before graphql-java serializes it:
 *
 *   - Lucee and ACF keep every number as a Double, which graphql-java writes for an ID field
 *     as "1.0": a whole number on a field typed ID (or a list of them) is written as "1".
 *   - ACF keeps a boolean as its own coldfusion.runtime.CFBoolean, which graphql-java's
 *     Boolean refuses: it becomes a java.lang.Boolean.
 */
component {

	variables.wrapperClasses = "graphql.schema.GraphQLNonNull,graphql.schema.GraphQLList";
	variables.decimalClasses = "java.lang.Double,java.lang.Float,java.math.BigDecimal";
	variables.isAdobe        = !structKeyExists( server, "boxlang" ) && findNoCase( "ColdFusion", server.coldfusion.productName ) > 0;

	any function forField( any value, required any environment ){
		if( isNull( arguments.value ) ){
			return javaCast( "null", "" );
		}
		if( !isIdField( arguments.environment ) ){
			return variables.isAdobe ? javaBoolean( arguments.value ) : arguments.value;
		}
		return idOf( arguments.value );
	}

	private any function javaBoolean( required any value ){
		if( isArray( arguments.value ) ){
			var items = [];
			for( var i = 1; i <= arrayLen( arguments.value ); i++ ){
				arrayAppend( items, arrayIsDefined( arguments.value, i ) ? javaBoolean( arguments.value[ i ] ) : javaCast( "null", "" ) );
			}
			return items;
		}
		if( isSimpleValue( arguments.value ) && arguments.value.getClass().getName() == "coldfusion.runtime.CFBoolean" ){
			return javaCast( "boolean", arguments.value );
		}
		return arguments.value;
	}

	private boolean function isIdField( required any environment ){
		var fieldType = arguments.environment.getFieldType();
		while( listFind( variables.wrapperClasses, fieldType.getClass().getName() ) ){
			fieldType = fieldType.getWrappedType();
		}
		return fieldType.getName() == "ID";
	}

	private any function idOf( required any value ){
		if( isArray( arguments.value ) ){
			var items = [];
			for( var i = 1; i <= arrayLen( arguments.value ); i++ ){
				arrayAppend( items, arrayIsDefined( arguments.value, i ) ? idOf( arguments.value[ i ] ) : javaCast( "null", "" ) );
			}
			return items;
		}
		if( !isSimpleValue( arguments.value ) || !listFind( variables.decimalClasses, arguments.value.getClass().getName() ) ){
			return arguments.value;
		}
		var exact = createObject( "java", "java.math.BigDecimal" ).init( toString( arguments.value ) ).stripTrailingZeros();
		return exact.scale() <= 0 ? exact.toBigInteger().toString() : arguments.value;
	}

}
