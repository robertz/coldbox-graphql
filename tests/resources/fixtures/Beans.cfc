/** Fills a bean through its setters, so fixtures don't rely on an engine's implicit constructor. */
component {
	function make( required string classPath, struct values = {} ){
		var bean = createObject( "component", arguments.classPath );
		for( var key in arguments.values ){
			invoke( bean, "set" & key, [ arguments.values[ key ] ] );
		}
		return bean;
	}
}
