/**
 * Bridges a single graphql-java DataFetcher call to WireBox-resolved resolver CFCs, per the
 * module's resolver convention. One instance is created per schema type at schema-build
 * time (see GraphQLService.wireResolvers) and wrapped as a Java graphql.schema.DataFetcher
 * via createDynamicProxy.
 *
 * Convention: {resolverBasePackage}.{TypeName}Resolver, method {fieldName}(). Falls back to
 * reading the field off the parent when no resolver class exists, or the resolver class
 * exists but doesn't implement the specific field method: through graphql-java's
 * PropertyDataFetcher for a struct, readFromInstance() for a class instance.
 *
 * A field marked @graphqlRequires (a bean's property, or a resolver method) asks
 * settings.authorizer before anything is read.
 */
component accessors="true" {

	property name="typeName";
	property name="resolverBasePackage";
	property name="javaClass";

	variables.classFiles               = "";
	variables.authorizer               = "";
	variables.guards                   = {};
	variables.resolverInstance         = "";
	variables.hasResolver              = false;
	variables.resolverChecked          = false;
	variables.propertyDataFetcherCache = {};
	variables.lockName                 = "coldboxgraphql-resolver-" & createUUID();
	variables.argumentValues           = new ArgumentValues();
	variables.context                  = new ExecutionContext();
	variables.fieldValues              = new FieldValues();

	/**
	 * @resolverBasePackage Dotted package, or "" for none.
	 * @guards { fieldName : { requirement, where } } for the type's guarded properties.
	 * @authorizer settings.authorizer, or "" for none.
	 */
	function init(
		required string typeName,
		required string resolverBasePackage,
		required any javaClass,
		required any classFiles,
		struct guards = {},
		any authorizer = ""
	){
		variables.typeName            = arguments.typeName;
		variables.resolverBasePackage = arguments.resolverBasePackage;
		variables.javaClass           = arguments.javaClass;
		variables.classFiles          = arguments.classFiles;
		variables.authorizer          = arguments.authorizer;
		variables.guards              = guardsWithResolvers( arguments.guards );

		if( !structIsEmpty( variables.guards ) && isSimpleValue( variables.authorizer ) ){
			throw(
				type    = "ColdboxGraphQL.ConfigurationException",
				message = "#variables.guards[ structKeyArray( variables.guards )[ 1 ] ].where# is marked @graphqlRequires, which needs settings.authorizer: ( requirement, context, info ) => boolean."
			);
		}
		return this;
	}

	/**
	 * The type's guarded fields: those given (a bean's properties) and the resolver class's
	 * guarded methods, read from its metadata so nothing is instantiated before the first
	 * request.
	 */
	private struct function guardsWithResolvers( required struct guards ){
		var all = duplicate( arguments.guards );
		if( !len( variables.resolverBasePackage ) || !variables.classFiles.classExists( resolverPath() ) ){
			return all;
		}
		var meta = variables.classFiles.metadataOf( resolverPath() );
		for( var fn in variables.classFiles.functionsOf( meta ) ){
			var guard = variables.classFiles.requirementOf( fn.annotations, meta );
			if( fn.access == "public" && guard.guarded ){
				all[ fn.name ] = { "requirement" : guard.requirement, "where" : "#meta.name#.#fn.name#()" };
			}
		}
		return all;
	}

	private string function resolverPath(){
		return variables.resolverBasePackage & "." & variables.typeName & "Resolver";
	}

	/**
	 * Single abstract method of graphql.schema.DataFetcher.
	 * `environment` is a raw graphql.schema.DataFetchingEnvironment.
	 */
	any function get( required any environment ){
		var fieldName = arguments.environment.getField().getName();

		if( structKeyExists( variables.guards, fieldName ) ){
			new Authorization( variables.authorizer ).check(
				requirement = variables.guards[ fieldName ].requirement,
				context     = variables.context.of( arguments.environment ),
				type        = variables.typeName,
				field       = fieldName,
				args        = variables.argumentValues.toCFML( arguments.environment.getArguments() )
			);
		}

		ensureResolverResolved();

		if( variables.hasResolver && structKeyExists( variables.resolverInstance, fieldName ) ){
			var resolved = invoke( variables.resolverInstance, fieldName, {
				source  : arguments.environment.getSource(),
				args    : variables.argumentValues.toCFML( arguments.environment.getArguments() ),
				context : variables.context.of( arguments.environment ),
				env     : arguments.environment
			} );
			return variables.fieldValues.forField( isNull( resolved ) ? javaCast( "null", "" ) : resolved, arguments.environment );
		}

		var source = arguments.environment.getSource();
		if( !isNull( source ) && isValid( "component", source ) ){
			return variables.fieldValues.forField( readFromInstance( source, fieldName ), arguments.environment );
		}

		// PropertyDataFetcher.fetching(fieldName) is a stateless static factory — safe to
		// build once per field and reuse, same as the resolver lookup above is memoized.
		if( !structKeyExists( variables.propertyDataFetcherCache, fieldName ) ){
			variables.propertyDataFetcherCache[ fieldName ] = variables.javaClass.create( "graphql.schema.PropertyDataFetcher" ).fetching( fieldName );
		}
		var read = variables.propertyDataFetcherCache[ fieldName ].get( arguments.environment );
		return variables.fieldValues.forField( isNull( read ) ? javaCast( "null", "" ) : read, arguments.environment );
	}

	/**
	 * graphql-java's PropertyDataFetcher finds nothing on a CFC instance, so those are read
	 * here: the getter, generated by accessors or written by hand, else a public member.
	 */
	private any function readFromInstance( required any source, required string fieldName ){
		if( structKeyExists( arguments.source, "get" & arguments.fieldName ) ){
			var read = invoke( arguments.source, "get" & arguments.fieldName );
			return isNull( read ) ? javaCast( "null", "" ) : read;
		}
		if( structKeyExists( arguments.source, arguments.fieldName ) && !isCustomFunction( arguments.source[ arguments.fieldName ] ) ){
			return arguments.source[ arguments.fieldName ];
		}
		return javaCast( "null", "" );
	}

	/**
	 * Built on the first request that needs it, and requests arrive together: the lock lets
	 * one build it, and resolverChecked is set last, so no request sees "checked" before the
	 * instance is in place.
	 */
	private void function ensureResolverResolved(){
		if( variables.resolverChecked ){
			return;
		}
		lock name="#variables.lockName#" type="exclusive" timeout="60" {
			if( variables.resolverChecked ){
				return;
			}
			if( len( variables.resolverBasePackage ) ){
				var found = variables.classFiles.resolverFor( resolverPath() );
				if( !isSimpleValue( found ) ){
					variables.resolverInstance = found;
					variables.hasResolver      = true;
				}
			}
			variables.resolverChecked = true;
		}
	}

}
