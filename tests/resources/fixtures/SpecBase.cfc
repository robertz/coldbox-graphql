/**
 * Specs that build their own GraphQLService from settings of their choosing (not the app's
 * singleton), over the classes and schemas under tests/resources/fixtures.
 */
component extends="coldbox.system.testing.BaseTestCase" {

	/**
	 * A GraphQLService built from the module's defaults with `settings` laid over them, the
	 * same way the app's singleton is built at startup.
	 */
	any function buildService( struct settings = {} ){
		var merged = {
			"schemaPaths"          : [],
			"resolverBasePackage"  : "",
			"modelPaths"           : [],
			"servicePaths"         : [],
			"enableIntrospection"  : true,
			"customScalarProvider" : "",
			"scalars"              : {},
			"loaders"              : {},
			"maskErrors"           : false
		};
		structAppend( merged, arguments.settings, true );
		var service = createObject( "component", "modroot.coldbox-graphql.models.GraphQLService" );
		getWireBox().autowire( service );
		service.setSettings( merged );
		service.onDIComplete();
		return service;
	}

	/** execute(), its graphql-java maps made plain structs and arrays through JSON. */
	struct function ask( required any service, required string query, struct queryVariables = {}, any context = "", string operationName = "" ){
		return plain( arguments.service.execute(
			query          = arguments.query,
			queryVariables = arguments.queryVariables,
			context        = arguments.context,
			operationName  = arguments.operationName
		) );
	}

	struct function plain( required struct result ){
		return deserializeJSON( serializeJSON( arguments.result ) );
	}

	/** An authorizer: the context's roles include the requirement. */
	any function roleAuthorizer(){
		return function( requirement, context, info ){
			return isStruct( context ) && arrayFindNoCase( context.roles ?: [], requirement ) > 0;
		};
	}

	struct function admin(){
		return { "roles" : [ "admin" ] };
	}

	array function namesOf( required array items, string key = "name" ){
		var names = [];
		for( var item in arguments.items ){
			arrayAppend( names, isNull( item ) ? "null" : item[ arguments.key ] );
		}
		return names;
	}

	/** Whether a key of a JSON-decoded struct is null or absent: ACF can't isNull() a member chain. */
	boolean function isNullAt( required struct container, required string key ){
		return !structKeyExists( arguments.container, arguments.key ) || isNull( arguments.container[ arguments.key ] );
	}

}
