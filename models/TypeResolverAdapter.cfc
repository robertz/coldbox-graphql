/**
 * Decides which object type a value is, for a field typed as an interface or a union.
 * Wrapped as a graphql.schema.TypeResolver via createDynamicProxy. In order:
 *
 *   1. {resolverBasePackage}.{InterfaceOrUnion}Resolver's resolveType( value, context, env ),
 *      when that class has one: it returns the type's name.
 *   2. A struct's __typename key.
 *   3. A class instance's class: the type generated from it, else its simple name.
 *
 * A name that isn't an object type in the schema resolves to nothing, which graphql-java
 * reports as an error on the field.
 */
component {

	variables.abstractName        = "";
	variables.resolverBasePackage = "";
	variables.classFiles          = "";
	variables.typeNamesByClass    = {};
	variables.resolverInstance    = "";
	variables.resolverChecked     = false;
	variables.lockName            = "coldboxgraphql-type-resolver-" & createUUID();
	variables.context             = new ExecutionContext();

	/** @typeNamesByClass { ClassSimpleName : GraphQL type name } for the generated types. */
	function init( required string abstractName, required string resolverBasePackage, required any classFiles, required struct typeNamesByClass ){
		variables.abstractName        = arguments.abstractName;
		variables.resolverBasePackage = arguments.resolverBasePackage;
		variables.classFiles          = arguments.classFiles;
		variables.typeNamesByClass    = arguments.typeNamesByClass;
		return this;
	}

	any function getType( required any environment ){
		var value    = arguments.environment.getObject();
		var typeName = nameFor( value ?: javaCast( "null", "" ), arguments.environment );
		if( !len( typeName ) ){
			return javaCast( "null", "" );
		}
		return arguments.environment.getSchema().getObjectType( typeName ) ?: javaCast( "null", "" );
	}

	private string function nameFor( any value, required any environment ){
		var custom = customResolver();
		if( !isSimpleValue( custom ) ){
			var named = custom.resolveType(
				value   = arguments.value ?: javaCast( "null", "" ),
				context = variables.context.of( arguments.environment ),
				env     = arguments.environment
			);
			return named ?: "";
		}
		if( isNull( arguments.value ) ){
			return "";
		}
		if( isValid( "component", arguments.value ) ){
			var simpleName = listLast( getMetadata( arguments.value ).name, "." );
			return variables.typeNamesByClass[ simpleName ] ?: simpleName;
		}
		if( isStruct( arguments.value ) ){
			return arguments.value.__typename ?: "";
		}
		return "";
	}

	/** Built once, under a lock, with resolverChecked set last: see DataFetcherAdapter.ensureResolverResolved(). */
	private any function customResolver(){
		if( variables.resolverChecked ){
			return variables.resolverInstance;
		}
		lock name="#variables.lockName#" type="exclusive" timeout="60" {
			if( !variables.resolverChecked ){
				if( len( variables.resolverBasePackage ) ){
					var candidate = variables.classFiles.resolverFor( variables.resolverBasePackage & "." & variables.abstractName & "Resolver" );
					if( !isSimpleValue( candidate ) && structKeyExists( candidate, "resolveType" ) ){
						variables.resolverInstance = candidate;
					}
				}
				variables.resolverChecked = true;
			}
		}
		return variables.resolverInstance;
	}

}
