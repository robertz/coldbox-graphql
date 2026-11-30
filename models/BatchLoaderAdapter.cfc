/**
 * One settings.loaders entry, ( keys, context ) => values, wrapped as an
 * org.dataloader.BatchLoader via createDynamicProxy. The function answers for every key at
 * once: an array with a value per key in the keys' order, or a struct by key (a key it has
 * nothing for becomes null).
 */
component {

	variables.loaderName = "";
	variables.loader     = "";
	variables.context    = "";

	function init( required string loaderName, required any loader, any context ){
		variables.loaderName = arguments.loaderName;
		variables.loader     = arguments.loader;
		variables.context    = arguments.context ?: "";
		return this;
	}

	any function load( required any keys ){
		var keyList = [];
		for( var key in arguments.keys.toArray() ){
			arrayAppend( keyList, key );
		}
		var loaded = variables.loader( keyList, variables.context );
		var values = createObject( "java", "java.util.ArrayList" ).init();

		if( !isNull( loaded ) && isStruct( loaded ) && !isValid( "component", loaded ) ){
			for( var key in keyList ){
				values.add( structKeyExists( loaded, toString( key ) ) ? loaded[ toString( key ) ] : javaCast( "null", "" ) );
			}
		} else if( !isNull( loaded ) && isArray( loaded ) && arrayLen( loaded ) == arrayLen( keyList ) ){
			for( var i = 1; i <= arrayLen( loaded ); i++ ){
				values.add( arrayIsDefined( loaded, i ) ? loaded[ i ] : javaCast( "null", "" ) );
			}
		} else {
			throw( message = "The #variables.loaderName# loader must return a struct by key, or an array with one value per key (#arrayLen( keyList )# asked for)." );
		}

		return createObject( "java", "java.util.concurrent.CompletableFuture" ).completedFuture( values );
	}

}
