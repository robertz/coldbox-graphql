/**
 * graphql-java hands a field's arguments over as java.util.Maps and Lists. This makes
 * them CFML structs and arrays, all the way down, and leaves every other value as it is:
 * what a custom scalar's parseValue returned (a date, a BigDecimal) reaches the resolver
 * unchanged. A key given as null stays in the struct, with a null value.
 */
component {

	variables.mapClass  = createObject( "java", "java.lang.Class" ).forName( "java.util.Map" );
	variables.listClass = createObject( "java", "java.lang.Class" ).forName( "java.util.List" );

	any function toCFML( any value ){
		if( isNull( arguments.value ) ){
			return javaCast( "null", "" );
		}
		if( isSimpleValue( arguments.value ) || isValid( "component", arguments.value ) ){
			return arguments.value;
		}
		if( variables.mapClass.isInstance( arguments.value ) ){
			var converted = structNew( "ordered" );
			var keys      = arguments.value.keySet().toArray();
			for( var key in keys ){
				var member = arguments.value.get( key );
				if( isNull( member ) ){
					converted[ toString( key ) ] = javaCast( "null", "" );
				} else {
					converted[ toString( key ) ] = toCFML( member );
				}
			}
			return converted;
		}
		if( variables.listClass.isInstance( arguments.value ) ){
			var items  = [];
			var values = arguments.value.toArray();
			for( var i = 1; i <= arrayLen( values ); i++ ){
				if( arrayIsDefined( values, i ) ){
					arrayAppend( items, toCFML( values[ i ] ) );
				} else {
					arrayAppend( items, javaCast( "null", "" ) );
				}
			}
			return items;
		}
		return arguments.value;
	}

}
