/**
 * Builds and holds the singleton graphql.GraphQL engine: parses/merges the consumer's SDL
 * files, adds the SDL generated from annotated classes (SchemaGenerator), wires
 * convention-based DataFetchers, registers scalars, and applies introspection visibility and
 * query limits. Built once, at application startup (see ModuleConfig.onLoad()) — not per
 * request.
 */
component singleton accessors="true" {

	property name="wirebox"        inject="wirebox";
	property name="settings"       inject="coldbox:moduleSettings:coldbox-graphql";
	property name="scalarRegistry" inject="ScalarRegistry@coldbox-graphql";
	// Resolves graphql-java classes consistently for the running engine — see
	// models/JavaClassFactory.cfc for why this can't simply be cbjavaloader everywhere.
	property name="javaClass"      inject="JavaClassFactory@coldbox-graphql";

	variables.engine       = "";
	variables.generatedSDL = "";
	variables.classFiles   = "";
	variables.specScalars  = [ "Int", "Float", "String", "Boolean", "ID" ];

	function onDIComplete(){
		buildSchema();
	}

	any function getEngine(){
		return variables.engine;
	}

	/**
	 * The raw graphql.schema.GraphQLSchema this module built — for SDL printing
	 * (graphql.schema.idl.SchemaPrinter), codegen tooling, or any other programmatic
	 * inspection. See README "Exposing the schema programmatically" for an example.
	 */
	any function getSchema(){
		return variables.engine.getGraphQLSchema();
	}

	/** The SDL generated from modelPaths and servicePaths; "" when neither is set. */
	string function getGeneratedSDL(){
		return variables.generatedSDL;
	}

	/** The whole executable schema as SDL, hand-written and generated together. */
	string function printSchema(){
		return variables.javaClass.create( "graphql.schema.idl.SchemaPrinter" ).init().print( getSchema() );
	}

	/**
	 * Executes a query or mutation and returns a plain struct — { data, errors } — so callers
	 * never touch graphql-java classes. errors is always an array (empty on success) of
	 * structs as the GraphQL spec has them: { message, path?, locations?, extensions? }.
	 * settings.onError, if given, is called once per error with
	 * { message, rawMessage, path, locations, type, classification, exception? }, exception
	 * being the one thrown, when there is one.
	 *
	 * @context Reaches every resolver's `context` argument, authorizer and loader: the
	 *          ColdBox event, for a request through the module's handler.
	 */
	struct function execute( required string query, struct queryVariables = {}, any context = "", string operationName = "" ){
		var executionInputBuilder = variables.javaClass.create( "graphql.ExecutionInput" )
			.newExecutionInput()
			.query( arguments.query );

		// GraphQLContext holds no nulls
		var graphQLContext = createObject( "java", "java.util.HashMap" ).init();
		if( !isNull( arguments.context ) ){
			graphQLContext.put( new ExecutionContext().key(), arguments.context );
			// the deprecated single context object, still filled for resolvers that read env.getContext()
			executionInputBuilder = executionInputBuilder.context( arguments.context );
		}
		executionInputBuilder = executionInputBuilder.graphQLContext( graphQLContext );

		if( len( arguments.operationName ) ){
			executionInputBuilder = executionInputBuilder.operationName( arguments.operationName );
		}
		if( !structIsEmpty( arguments.queryVariables ) ){
			executionInputBuilder = executionInputBuilder.variables( toJavaMap( arguments.queryVariables ) );
		}
		if( isStruct( variables.settings.loaders ?: "" ) && !structIsEmpty( variables.settings.loaders ) ){
			executionInputBuilder = executionInputBuilder.dataLoaderRegistry( loaderRegistryFor( arguments.context ?: "" ) );
		}

		var details = [];
		var data    = javaCast( "null", "" );
		try{
			var result = variables.engine.execute( executionInputBuilder.build() );
			data       = result.getData();
			for( var error in result.getErrors().toArray() ){
				arrayAppend( details, describeError( error ) );
			}
		} catch( any e ){
			// a scalar's serialize failure escapes graphql-java through the dynamic proxy; anything else is a real failure
			if( !reFind( "^graphql\.schema\.Coercing[A-Za-z]*Exception$", e.type ) ){
				rethrow;
			}
			var fromResult = e.type == "graphql.schema.CoercingSerializeException";
			arrayAppend( details, {
				"rawMessage"     : e.message,
				"message"        : e.message,
				"path"           : [],
				"locations"      : [],
				"type"           : fromResult ? e.type : "",
				"classification" : "",
				"thrown"         : fromResult,
				"exception"      : e
			} );
		}

		if( isFunctionValue( variables.settings.onError ?: "" ) ){
			for( var detail in details ){
				variables.settings.onError( detail );
			}
		}

		var clientErrors = [];
		for( var detail in details ){
			arrayAppend( clientErrors, specErrorOf( maskedOf( detail ) ) );
		}
		return {
			"data"   : isNull( data ) ? javaCast( "null", "" ) : data,
			"errors" : clientErrors
		};
	}

	/**
	 * execute() for a GraphQL-over-HTTP request body: { query, variables?, operationName? } as
	 * a struct, or as the JSON text it arrived as. A body that can't be run is answered with
	 * an entry in errors rather than an exception.
	 */
	struct function handle( required any body, any context = "" ){
		var parsed = parseRequest( arguments.body );
		if( len( parsed.problem ) ){
			return refusalOf( parsed.problem );
		}
		return execute(
			query          = parsed.query,
			queryVariables = parsed.variables,
			context        = arguments.context ?: "",
			operationName  = parsed.operationName
		);
	}

	/**
	 * Reads a GraphQL-over-HTTP request body. An operationName that isn't a string is taken as
	 * not given.
	 *
	 * @return { problem ("" when the body can be run), query, variables, operationName }
	 */
	struct function parseRequest( required any body ){
		var parsed = { "problem" : "", "query" : "", "variables" : {}, "operationName" : "" };
		var requestBody = arguments.body;
		if( isSimpleValue( requestBody ) ){
			if( !len( trim( requestBody ) ) ){
				requestBody = "{}";
			}
			if( !isJSON( requestBody ) ){
				parsed.problem = "The request body isn't valid JSON.";
				return parsed;
			}
			requestBody = deserializeJSON( requestBody );
		}
		if( !isStruct( requestBody ) ){
			parsed.problem = "The request body must be a JSON object.";
			return parsed;
		}

		// structKeyExists() rather than ?:, which on ACF also falls back for false and 0
		var query = structKeyExists( requestBody, "query" ) ? requestBody.query : "";
		if( !isSimpleValue( query ) || !len( trim( query ) ) ){
			parsed.problem = "Missing required 'query' field.";
			return parsed;
		}
		var queryVariables = structKeyExists( requestBody, "variables" ) ? requestBody.variables : {};
		// ACF reads a JSON null as ""
		if( isSimpleValue( queryVariables ) && !len( queryVariables ) ){
			queryVariables = {};
		}
		if( !isStruct( queryVariables ) ){
			parsed.problem = "The request's 'variables' must be an object.";
			return parsed;
		}
		var operationName = structKeyExists( requestBody, "operationName" ) ? requestBody.operationName : "";

		parsed.query         = query;
		parsed.variables     = queryVariables;
		parsed.operationName = isSimpleValue( operationName ) ? trim( operationName ) : "";
		return parsed;
	}

	struct function refusalOf( required string message ){
		return {
			"data"   : javaCast( "null", "" ),
			"errors" : [ { "message" : arguments.message } ]
		};
	}

	/**
	 * What a client sees of an exception a resolver or service function threw, under
	 * settings.maskErrors: a fixed message and no type for true, the function's answer for a
	 * function. The module's own refusals (ColdboxGraphQL.*) and errors in the query itself
	 * say nothing about the app's insides, and pass as they are.
	 */
	private struct function maskedOf( required struct detail ){
		var mask = structKeyExists( variables.settings, "maskErrors" ) ? variables.settings.maskErrors : false;
		if( !arguments.detail.thrown || left( arguments.detail.type, 15 ) == "ColdboxGraphQL." ){
			return arguments.detail;
		}
		if( !isFunctionValue( mask ) && !( isBoolean( mask ) && mask ) ){
			return arguments.detail;
		}
		var shown = structCopy( arguments.detail );
		if( isFunctionValue( mask ) ){
			shown.message = mask( arguments.detail );
		} else {
			shown.message = "Internal server error";
			shown.type    = "";
		}
		shown.rawMessage = shown.message;
		return shown;
	}

	/**
	 * What's known about one graphql-java error. For an exception thrown by a resolver or
	 * service method, message is the exception's own (graphql-java's reads "Exception while
	 * fetching data (/path) : message") and type is its CFML type.
	 */
	private struct function describeError( required any error ){
		var detail = {
			"rawMessage"     : arguments.error.getMessage() ?: "",
			"message"        : arguments.error.getMessage() ?: "",
			"path"           : [],
			"locations"      : [],
			"type"           : "",
			"classification" : "",
			"thrown"         : false
		};

		try{
			detail.classification = toString( arguments.error.getErrorType() );
		} catch( any ignored ){
		}
		try{
			var segments = arguments.error.getPath();
			if( !isNull( segments ) ){
				for( var segment in segments.toArray() ){
					arrayAppend( detail.path, isNumeric( segment ) ? int( segment ) : toString( segment ) );
				}
			}
		} catch( any ignored ){
		}
		try{
			var locations = arguments.error.getLocations();
			if( !isNull( locations ) ){
				for( var location in locations.toArray() ){
					arrayAppend( detail.locations, { "line" : location.getLine(), "column" : location.getColumn() } );
				}
			}
		} catch( any ignored ){
		}

		if( arguments.error.getClass().getName() == "graphql.ExceptionWhileDataFetching" ){
			var thrown = unwrapped( arguments.error.getException() );
			detail.exception = thrown;
			detail.thrown    = true;
			detail.message   = thrown.getMessage() ?: detail.rawMessage;
			detail.type      = typeOf( thrown );
		}
		return detail;
	}

	/** A dynamic proxy hands a checked exception back wrapped: the one the CFC threw is inside. */
	private any function unwrapped( required any thrown ){
		var current = arguments.thrown;
		while( listFindNoCase( "java.lang.reflect.UndeclaredThrowableException,java.lang.reflect.InvocationTargetException,java.util.concurrent.CompletionException", current.getClass().getName() ) ){
			var cause = current.getCause();
			if( isNull( cause ) ){
				break;
			}
			current = cause;
		}
		return current;
	}

	/**
	 * The CFML exception type: Lucee keeps a custom one in getCustomTypeAsString() and its own
	 * in getTypeAsString(); BoxLang in getType(). Anything else is named by its Java class.
	 */
	private string function typeOf( required any thrown ){
		var current = arguments.thrown;
		// Lucee hands a CFML exception out of a dynamic proxy wrapped
		if( current.getClass().getName() == "lucee.runtime.exp.PageRuntimeException" ){
			try{
				current = current.getPageException();
			} catch( any ignored ){
			}
		}
		var type = "";
		try{
			type = current.getCustomTypeAsString();
		} catch( any ignored ){
		}
		if( isNull( type ) || !isSimpleValue( type ) || !len( type ) ){
			try{
				type = current.getTypeAsString();
			} catch( any ignored ){
			}
		}
		if( isNull( type ) || !isSimpleValue( type ) || !len( type ) || type == "custom" ){
			try{
				type = current.getType();
			} catch( any ignored ){
			}
		}
		if( isNull( type ) || !isSimpleValue( type ) || !len( type ) ){
			return arguments.thrown.getClass().getName();
		}
		return type;
	}

	private struct function specErrorOf( required struct detail ){
		var specError = { "message" : arguments.detail.message };
		if( arrayLen( arguments.detail.path ) ){
			specError[ "path" ] = arguments.detail.path;
		}
		if( arrayLen( arguments.detail.locations ) ){
			specError[ "locations" ] = arguments.detail.locations;
		}
		var extensions = {};
		if( len( arguments.detail.type ) ){
			extensions[ "type" ] = arguments.detail.type;
		}
		if( len( arguments.detail.classification ) ){
			extensions[ "classification" ] = arguments.detail.classification;
		}
		if( !structIsEmpty( extensions ) ){
			specError[ "extensions" ] = extensions;
		}
		return specError;
	}

	/**
	 * A DataLoader per settings.loaders entry, new for each execution so nothing is cached
	 * across requests. A resolver asks for one value with env.getDataLoader( "name" ).load( key )
	 * and returns that; graphql-java collects the keys asked for across a level of the query
	 * and calls the loader once.
	 */
	private any function loaderRegistryFor( any context ){
		var registryBuilder = variables.javaClass.create( "org.dataloader.DataLoaderRegistry" ).newRegistry();
		for( var loaderName in variables.settings.loaders ){
			var batchLoader = new BatchLoaderAdapter( loaderName, variables.settings.loaders[ loaderName ], arguments.context ?: "" );
			registryBuilder = registryBuilder.register(
				toString( loaderName ),
				variables.javaClass.create( "org.dataloader.DataLoaderFactory" ).newDataLoader( createDynamicProxy( batchLoader, [ "org.dataloader.BatchLoader" ] ) )
			);
		}
		return registryBuilder.build();
	}

	/**
	 * graphql-java's ExecutionInput.Builder.variables() defensively copies the incoming map
	 * via `new LinkedHashMap<>(yourMap)`, which builds itself by iterating entrySet(). BoxLang's
	 * IStruct implements java.util.Map<Key, Object> (not <String, Object>) — its entrySet()
	 * yields ortus.boxlang.runtime.scopes.Key objects as keys, so graphql-java's later
	 * containsKey("x") lookups (plain String) silently miss and every variable reads as "not
	 * provided". Converting to a real java.util.LinkedHashMap/ArrayList with actual String keys
	 * — all the way down — sidesteps the mismatch.
	 *
	 * A JSON null inside the variables ({ "note": null }, [ "a", null ]) has to be read with
	 * `?:` or arrayIsDefined(): on Lucee, reading a null struct member or array element
	 * directly throws ("the value from key [note] is NULL").
	 */
	private any function toJavaMap( required struct source ){
		var target = createObject( "java", "java.util.LinkedHashMap" ).init();
		for( var key in structKeyArray( arguments.source ) ){
			var member = structKeyExists( arguments.source, key ) ? arguments.source[ key ] : javaCast( "null", "" );
			target.put( toString( key ), isNull( member ) ? javaCast( "null", "" ) : toJavaValue( member ) );
		}
		return target;
	}

	private any function toJavaValue( any value ){
		if( isNull( arguments.value ) ){
			return javaCast( "null", "" );
		}
		if( isStruct( arguments.value ) && !isValid( "component", arguments.value ) ){
			return toJavaMap( arguments.value );
		}
		if( isArray( arguments.value ) ){
			var target = createObject( "java", "java.util.ArrayList" ).init();
			for( var i = 1; i <= arrayLen( arguments.value ); i++ ){
				target.add( arrayIsDefined( arguments.value, i ) ? toJavaValue( arguments.value[ i ] ) : javaCast( "null", "" ) );
			}
			return target;
		}
		// a CFML true/false on ACF, which graphql-java's Boolean refuses
		if( isSimpleValue( arguments.value ) && arguments.value.getClass().getName() == "coldfusion.runtime.CFBoolean" ){
			return javaCast( "boolean", arguments.value );
		}
		return arguments.value;
	}

	private void function buildSchema(){
		validateSettings();
		variables.classFiles = new ClassFiles(
			wirebox         = variables.wirebox,
			instanceFactory = isFunctionValue( variables.settings.instanceFactory ?: "" ) ? variables.settings.instanceFactory : ""
		);

		var schemaFiles = resolveSchemaFiles( variables.settings.schemaPaths ?: [] );
		if( hasSetting( "schemaPaths" ) && arrayLen( schemaFiles ) == 0 ){
			throw(
				type    = "ColdboxGraphQL.ConfigurationException",
				message = "schemaPaths did not resolve to any .graphqls files.",
				detail  = "Paths checked: " & arrayToList( variables.settings.schemaPaths, ", " )
			);
		}

		var mergedRegistry = parseAndMergeSchemas( schemaFiles );
		var generated      = new SchemaGenerator( variables.classFiles ).generate(
			modelPaths        = variables.settings.modelPaths ?: [],
			servicePaths      = variables.settings.servicePaths ?: [],
			existingTypeNames = declaredNamesIn( mergedRegistry )
		);
		variables.generatedSDL = generated.sdl;

		if( len( generated.sdl ) ){
			try{
				mergedRegistry = mergedRegistry.merge( variables.javaClass.create( "graphql.schema.idl.SchemaParser" ).init().parse( generated.sdl ) );
			} catch( any e ){
				throwSchemaProblem( "The SDL generated from modelPaths/servicePaths can't be added to the schema", e, generated.sdl );
			}
		}

		// outside any catch: a failing scalar, service constructor or instanceFactory is reported as itself
		var runtimeWiringBuilder = variables.javaClass.create( "graphql.schema.idl.RuntimeWiring" ).newRuntimeWiring();
		wireScalars( runtimeWiringBuilder, mergedRegistry );
		wireResolvers( runtimeWiringBuilder, mergedRegistry, generated );

		if( !introspectionEnabled() ){
			runtimeWiringBuilder.fieldVisibility(
				variables.javaClass.create( "graphql.schema.visibility.NoIntrospectionGraphqlFieldVisibility" ).NO_INTROSPECTION_FIELD_VISIBILITY
			);
		}

		var runtimeWiring = runtimeWiringBuilder.build();
		var graphQLSchema = "";
		try{
			graphQLSchema = variables.javaClass.create( "graphql.schema.idl.SchemaGenerator" ).init()
				.makeExecutableSchema( mergedRegistry, runtimeWiring );
		} catch( any e ){
			// with nothing generated, graphql-java's own error is the whole story
			if( !len( generated.sdl ) ){
				rethrow;
			}
			throwSchemaProblem( "The schema, hand-written and generated together, isn't valid", e, generated.sdl );
		}

		var engineBuilder = variables.javaClass.create( "graphql.GraphQL" ).newGraphQL( graphQLSchema );
		var limits        = createObject( "java", "java.util.ArrayList" ).init();
		if( !isUnset( "maxQueryDepth" ) ){
			limits.add( variables.javaClass.create( "graphql.analysis.MaxQueryDepthInstrumentation" ).init( javaCast( "int", variables.settings.maxQueryDepth ) ) );
		}
		if( !isUnset( "maxQueryComplexity" ) ){
			limits.add( variables.javaClass.create( "graphql.analysis.MaxQueryComplexityInstrumentation" ).init( javaCast( "int", variables.settings.maxQueryComplexity ) ) );
		}
		if( !limits.isEmpty() ){
			engineBuilder = engineBuilder.instrumentation(
				variables.javaClass.create( "graphql.execution.instrumentation.ChainedInstrumentation" ).init( limits )
			);
		}
		variables.engine = engineBuilder.build();
	}

	/** throw() keeps no cause, so the original's type and stack go along as extendedInfo. */
	private void function throwSchemaProblem( required string what, required any original, required string generatedSDL ){
		throw(
			type         = "ColdboxGraphQL.ConfigurationException",
			message      = arguments.what & ": " & arguments.original.message,
			detail       = arguments.generatedSDL,
			extendedInfo = ( arguments.original.type ?: "" ) & chr( 10 ) & ( arguments.original.stackTrace ?: "" )
		);
	}

	private boolean function introspectionEnabled(){
		return !structKeyExists( variables.settings, "enableIntrospection" ) || variables.settings.enableIntrospection;
	}

	private boolean function hasSetting( required string name ){
		return isArray( variables.settings[ arguments.name ] ?: "" ) && arrayLen( variables.settings[ arguments.name ] ) > 0;
	}

	/** A function setting left at "" (or not given at all) is unset. */
	private boolean function isUnset( required string name ){
		if( !structKeyExists( variables.settings, arguments.name ) ){
			return true;
		}
		var value = variables.settings[ arguments.name ];
		return isSimpleValue( value ) && !len( value );
	}

	private boolean function isFunctionValue( any value ){
		return !isNull( arguments.value ) && ( isCustomFunction( arguments.value ) || isClosure( arguments.value ) );
	}

	private array function declaredNamesIn( required any typeRegistry ){
		var names = [];
		for( var name in arguments.typeRegistry.types().keySet().toArray() ){
			arrayAppend( names, toString( name ) );
		}
		for( var name in arguments.typeRegistry.scalars().keySet().toArray() ){
			arrayAppend( names, toString( name ) );
		}
		return names;
	}

	/**
	 * A schema has to come from somewhere: .graphqls files (schemaPaths), annotated classes
	 * (modelPaths, servicePaths), or both. Without annotated classes every resolver is a
	 * {Type}Resolver, so resolverBasePackage is required; with them it is optional.
	 */
	private void function validateSettings(){
		for( var name in [ "schemaPaths", "modelPaths", "servicePaths" ] ){
			if( structKeyExists( variables.settings, name ) && !isArray( variables.settings[ name ] ) ){
				throw( type = "ColdboxGraphQL.ConfigurationException", message = "#name# must be an array of paths." );
			}
		}
		var codeFirst = hasSetting( "modelPaths" ) || hasSetting( "servicePaths" );
		if( !hasSetting( "schemaPaths" ) && !codeFirst ){
			throw(
				type    = "ColdboxGraphQL.ConfigurationException",
				message = "No schemaPaths configured for the coldbox-graphql module.",
				detail  = "Set moduleSettings['coldbox-graphql'].schemaPaths to an array of .graphqls file paths in your app's config/ColdBox.cfc, or modelPaths/servicePaths to generate the schema from annotated classes."
			);
		}
		if( !codeFirst && !len( trim( variables.settings.resolverBasePackage ?: "" ) ) ){
			throw(
				type    = "ColdboxGraphQL.ConfigurationException",
				message = "No resolverBasePackage configured for the coldbox-graphql module.",
				detail  = "Set moduleSettings['coldbox-graphql'].resolverBasePackage in your app's config/ColdBox.cfc, e.g. 'models.resolvers'."
			);
		}
		if( !isUnset( "instanceFactory" ) && !isFunctionValue( variables.settings.instanceFactory ) ){
			throw( type = "ColdboxGraphQL.ConfigurationException", message = "instanceFactory must be a function: ( classPath, meta, kind ) => instance." );
		}
		for( var name in [ "authorizer", "onError" ] ){
			if( !isUnset( name ) && !isFunctionValue( variables.settings[ name ] ) ){
				throw( type = "ColdboxGraphQL.ConfigurationException", message = "#name# must be a function." );
			}
		}
		for( var name in [ "maxQueryDepth", "maxQueryComplexity" ] ){
			if( isUnset( name ) ){
				continue;
			}
			var limit = variables.settings[ name ];
			if( !( isSimpleValue( limit ) && isNumeric( limit ) && int( limit ) == limit && limit > 0 ) ){
				throw( type = "ColdboxGraphQL.ConfigurationException", message = "#name# must be a whole number above zero." );
			}
		}
		var introspection = structKeyExists( variables.settings, "enableIntrospection" ) ? variables.settings.enableIntrospection : true;
		if( !( isSimpleValue( introspection ) && isBoolean( introspection ) ) ){
			throw( type = "ColdboxGraphQL.ConfigurationException", message = "enableIntrospection must be true or false." );
		}
		var mask = structKeyExists( variables.settings, "maskErrors" ) ? variables.settings.maskErrors : false;
		if( !isFunctionValue( mask ) && !( isSimpleValue( mask ) && isBoolean( mask ) ) ){
			throw( type = "ColdboxGraphQL.ConfigurationException", message = "maskErrors must be true, false or a function: ( detail ) => message." );
		}
		var loaders = variables.settings.loaders ?: {};
		if( !( isSimpleValue( loaders ) && !len( loaders ) ) ){
			var validLoaders = isStruct( loaders );
			if( validLoaders ){
				for( var loaderName in loaders ){
					if( !isFunctionValue( loaders[ loaderName ] ?: "" ) ){
						validLoaders = false;
					}
				}
			}
			if( !validLoaders ){
				throw( type = "ColdboxGraphQL.ConfigurationException", message = "loaders must be a struct of { name : ( keys, context ) => values }." );
			}
		}
		var scalars = variables.settings.scalars ?: {};
		if( !isStruct( scalars ) && !( isSimpleValue( scalars ) && !len( scalars ) ) ){
			throw( type = "ColdboxGraphQL.ConfigurationException", message = "scalars must be a struct of { ScalarName : { serialize, parseValue } }." );
		}
	}

	private array function resolveSchemaFiles( required array configuredPaths ){
		var resolved = [];

		for( var rawPath in arguments.configuredPaths ){
			var expandedPath = onDisk( rawPath );

			if( directoryExists( expandedPath ) ){
				arrayAppend( resolved, directoryList( expandedPath, false, "path", "*.graphqls" ), true );
			} else if( find( "*", expandedPath ) ){
				var baseDir = getDirectoryFromPath( expandedPath );
				var filter  = getFileFromPath( expandedPath );
				if( directoryExists( baseDir ) ){
					arrayAppend( resolved, directoryList( baseDir, false, "path", filter ), true );
				} else {
					throw(
						type    = "ColdboxGraphQL.ConfigurationException",
						message = "Configured schema path does not exist: " & rawPath & " (resolved directory " & baseDir & " does not exist)"
					);
				}
			} else if( fileExists( expandedPath ) ){
				arrayAppend( resolved, expandedPath );
			} else {
				throw(
					type    = "ColdboxGraphQL.ConfigurationException",
					message = "Configured schema path does not exist: " & rawPath & " (resolved to " & expandedPath & ")"
				);
			}
		}

		return resolved;
	}

	/**
	 * A configured path as a filesystem path: through expandPath() (the webroot and mappings)
	 * when that names something on disk, else as given. ACF's expandPath() reads an absolute
	 * filesystem path as one under the webroot, so such a path only resolves as given.
	 */
	private string function onDisk( required string rawPath ){
		var expanded = expandPath( arguments.rawPath );
		if( isOnDisk( expanded ) || !isOnDisk( arguments.rawPath ) ){
			return expanded;
		}
		return arguments.rawPath;
	}

	private boolean function isOnDisk( required string path ){
		if( find( "*", arguments.path ) ){
			return directoryExists( getDirectoryFromPath( arguments.path ) );
		}
		return fileExists( arguments.path ) || directoryExists( arguments.path );
	}

	private any function parseAndMergeSchemas( required array schemaFiles ){
		var schemaParser   = variables.javaClass.create( "graphql.schema.idl.SchemaParser" ).init();
		var mergedRegistry = variables.javaClass.create( "graphql.schema.idl.TypeDefinitionRegistry" ).init();

		for( var filePath in arguments.schemaFiles ){
			mergedRegistry = mergedRegistry.merge( schemaParser.parse( fileRead( filePath ) ) );
		}

		return mergedRegistry;
	}

	/**
	 * Every scalar the schema declares needs its conversions: from customScalarProvider (built
	 * GraphQLScalarType instances), else settings.scalars, else the module's own
	 * (BuiltInScalars: DateTime and Long). typeRegistry.scalars() also lists the five the
	 * GraphQL spec defines, which graphql-java wires itself.
	 */
	private void function wireScalars( required any runtimeWiringBuilder, required any typeRegistry ){
		var provided = {};
		for( var scalarType in variables.scalarRegistry.getScalars( variables.settings.customScalarProvider ?: "" ) ){
			provided[ scalarType.getName() ] = true;
			arguments.runtimeWiringBuilder.scalar( scalarType );
		}

		var configured = variables.settings.scalars ?: {};
		if( !isStruct( configured ) ){
			configured = {};
		}
		var builtIn = new BuiltInScalars();

		for( var scalarName in arguments.typeRegistry.scalars().keySet().toArray() ){
			scalarName = toString( scalarName );
			if( arrayContains( variables.specScalars, scalarName ) || structKeyExists( provided, scalarName ) ){
				continue;
			}
			var handlers = structKeyExists( configured, scalarName ) ? configured[ scalarName ] : builtIn.handlersFor( scalarName );
			if( !isStruct( handlers ) || !isFunctionValue( handlers.serialize ?: "" ) || !isFunctionValue( handlers.parseValue ?: "" ) ){
				throw(
					type    = "ColdboxGraphQL.ConfigurationException",
					message = "The schema declares scalar #scalarName#, which needs settings.scalars.#scalarName# = { serialize, parseValue } (functions taking the one value), or a customScalarProvider that builds it."
				);
			}

			var coercing = createDynamicProxy(
				new ScalarCoercing( scalarName = scalarName, handlers = handlers, javaClass = variables.javaClass ),
				[ "graphql.schema.Coercing" ]
			);
			arguments.runtimeWiringBuilder.scalar(
				variables.javaClass.create( "graphql.schema.GraphQLScalarType" ).newScalar().name( scalarName ).coercing( coercing ).build()
			);
		}
	}

	/**
	 * Every object type gets the convention as its default fetcher ({Type}Resolver, else the
	 * field read off the parent). A field generated from a service method or a bean's
	 * @graphqlField function gets that function instead. Interfaces and unions get a type
	 * resolver.
	 *
	 * createDynamicProxy() has no per-call classpath override — unlike javaClass.create(), it
	 * can only see classes already on the real application classpath. This is why Lucee/ACF
	 * still require the this.javaSettings install step (see README); on BoxLang 1.8.0+
	 * cbjavaloader uses the native request classloader, so this resolves with no extra
	 * configuration at all.
	 */
	private void function wireResolvers( required any runtimeWiringBuilder, required any typeRegistry, required struct generated ){
		var resolverBasePackage = trim( variables.settings.resolverBasePackage ?: "" );
		var instances           = {};
		var authorizer          = isFunctionValue( variables.settings.authorizer ?: "" ) ? variables.settings.authorizer : "";

		var typeNamesByClass = {};
		for( var simpleName in arguments.generated.models ){
			if( len( arguments.generated.models[ simpleName ].typeName ) ){
				typeNamesByClass[ simpleName ] = arguments.generated.models[ simpleName ].typeName;
			}
		}

		// Iterate via a raw java.util.Iterator rather than CFML for-in over the Map, since
		// for-in support over java.util.Map varies across CFML engines.
		var entryIterator = arguments.typeRegistry.types().entrySet().iterator();
		while( entryIterator.hasNext() ){
			var entry          = entryIterator.next();
			var typeName       = entry.getKey();
			var definitionType = entry.getValue().getClass().getName();

			if( definitionType == "graphql.language.InterfaceTypeDefinition" || definitionType == "graphql.language.UnionTypeDefinition" ){
				var typeResolver = new TypeResolverAdapter( typeName, resolverBasePackage, variables.classFiles, typeNamesByClass );
				arguments.runtimeWiringBuilder.type(
					variables.javaClass.create( "graphql.schema.idl.TypeRuntimeWiring" )
						.newTypeWiring( typeName )
						.typeResolver( createDynamicProxy( typeResolver, [ "graphql.schema.TypeResolver" ] ) )
						.build()
				);
				continue;
			}
			if( definitionType != "graphql.language.ObjectTypeDefinition" ){
				continue;
			}

			var adapter = new DataFetcherAdapter(
				typeName            = typeName,
				resolverBasePackage = resolverBasePackage,
				javaClass           = variables.javaClass,
				classFiles          = variables.classFiles,
				guards              = arguments.generated.guards[ typeName ] ?: {},
				authorizer          = authorizer
			);
			var typeWiringBuilder = variables.javaClass.create( "graphql.schema.idl.TypeRuntimeWiring" )
				.newTypeWiring( typeName )
				.defaultDataFetcher( createDynamicProxy( adapter, [ "graphql.schema.DataFetcher" ] ) );

			for( var operation in arguments.generated.operations ){
				if( operation.rootType != typeName ){
					continue;
				}
				if( operation.guarded && isSimpleValue( authorizer ) ){
					throw(
						type    = "ColdboxGraphQL.ConfigurationException",
						message = "#operation.where# is marked @graphqlRequires, which needs settings.authorizer: ( requirement, context, info ) => boolean."
					);
				}
				if( len( operation.classPath ) && !structKeyExists( instances, operation.classPath ) ){
					instances[ operation.classPath ] = variables.classFiles.build( operation.classPath, "service" );
				}
				var fetcher = new MethodDataFetcher(
					instance   = len( operation.classPath ) ? instances[ operation.classPath ] : "",
					operation  = operation,
					models     = arguments.generated.models,
					classFiles = variables.classFiles,
					authorizer = authorizer
				);
				typeWiringBuilder = typeWiringBuilder.dataFetcher( operation.fieldName, createDynamicProxy( fetcher, [ "graphql.schema.DataFetcher" ] ) );
			}

			arguments.runtimeWiringBuilder.type( typeWiringBuilder.build() );
		}
	}

}
