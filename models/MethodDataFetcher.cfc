/**
 * The DataFetcher behind one generated field: calls the function it was generated from.
 * Wrapped as a graphql.schema.DataFetcher via createDynamicProxy.
 *
 * For a Query/Mutation field the function is a service's, on the one instance built at
 * startup. For a bean's @graphqlField function it's called on the field's source.
 *
 * Each GraphQL argument goes to the parameter of the same name, its values as graphql-java
 * coerced them (ArgumentValues). One left out isn't passed, so the function's own default
 * applies.
 *
 * One given as null is never quietly replaced: a parameter with a default takes the default
 * whenever it receives null, so a null can only reach a parameter that has none; for one
 * that has, the field fails and says so. (A plain default is in the schema as a non-null
 * argument, which refuses the null before it gets here; this catches the defaults that are
 * expressions.)
 *
 * Parameters named `context` and `env` get what a resolver's would, and `args` the arguments
 * as plain structs and arrays — the one place an explicit null can be told from a key that
 * was left out.
 *
 * An argument for a parameter typed as an @graphqlInput class arrives as an instance of it,
 * set through its setters; so do the beans nested in it and lists of them.
 */
component {

	variables.instance       = "";
	variables.operation      = {};
	variables.models         = {};
	variables.classFiles     = "";
	variables.authorizer     = "";
	variables.defaulted      = "";
	variables.isBoxLang      = structKeyExists( server, "boxlang" );
	variables.argumentValues = new ArgumentValues();
	variables.context        = new ExecutionContext();
	variables.fieldValues    = new FieldValues();
	variables.textClass      = createObject( "java", "java.lang.Class" ).forName( "java.lang.CharSequence" );

	/**
	 * @instance The service instance, or "" to call the function on the field's source.
	 * @operation As SchemaGenerator.generate() lists it.
	 * @authorizer settings.authorizer, or "" for none.
	 */
	function init( required any instance, required struct operation, required struct models, required any classFiles, required any authorizer ){
		variables.instance   = arguments.instance;
		variables.operation  = arguments.operation;
		variables.models     = arguments.models;
		variables.classFiles = arguments.classFiles;
		variables.authorizer = arguments.authorizer;
		return this;
	}

	any function get( required any environment ){
		var given  = variables.argumentValues.toCFML( arguments.environment.getArguments() );
		var target = variables.instance;

		if( variables.operation.guarded ){
			new Authorization( variables.authorizer ).check(
				requirement = variables.operation.requirement,
				context     = variables.context.of( arguments.environment ),
				type        = variables.operation.rootType,
				field       = variables.operation.fieldName,
				args        = given
			);
		}

		if( isSimpleValue( target ) ){
			var source = arguments.environment.getSource();
			// a resolver may have returned a struct for this type rather than the bean
			if( isNull( source ) || !isValid( "component", source ) || !structKeyExists( source, variables.operation.methodName ) ){
				if( isNull( source ) || !isStruct( source ) || !structKeyExists( source, variables.operation.fieldName ) ){
					return javaCast( "null", "" );
				}
				// a component's own function of that name isn't the field's value
				var member = source[ variables.operation.fieldName ];
				if( isNull( member ) || isCustomFunction( member ) || isClosure( member ) ){
					return javaCast( "null", "" );
				}
				return variables.fieldValues.forField( member, arguments.environment );
			}
			target = source;
		}

		var collected = {};
		// structKeyExists() is false for a key whose value is null
		var givenKeys = structKeyArray( given );
		for( var parameter in variables.operation.parameters ){
			var argumentName = parameter.argumentName ?: parameter.name;
			if( parameter.name == "context" ){
				collected[ parameter.name ] = variables.context.of( arguments.environment );
			} else if( parameter.name == "env" ){
				collected[ parameter.name ] = arguments.environment;
			} else if( parameter.name == "args" ){
				collected[ parameter.name ] = given;
			} else if( structKeyExists( given, argumentName ) && !isNull( given[ argumentName ] ) ){
				collected[ parameter.name ] = valueFor( given[ argumentName ], parameter.type, parameter.annotations.graphqlType ?: "" );
			} else if( arrayContainsNoCase( givenKeys, argumentName ) && hasDefault( target, parameter ) ){
				throw(
					type    = "ColdboxGraphQL.NullArgument",
					message = "#variables.operation.rootType#.#variables.operation.fieldName#: #parameter.name# was given as null, but it has a default, which would be used instead. Leave #parameter.name# out to take the default."
				);
			}
		}

		var result = invoke( target, variables.operation.methodName, collected );
		return variables.fieldValues.forField( isNull( result ) ? javaCast( "null", "" ) : result, arguments.environment );
	}

	/**
	 * Whether the function has a default for this parameter. Lucee and ACF say so in the
	 * metadata. BoxLang's metadata has null for a default that is an expression
	 * (`since = now()`) just as for none, so there the compiled function is asked.
	 */
	private boolean function hasDefault( required any target, required struct parameter ){
		if( isSimpleValue( variables.defaulted ) ){
			var found = {};
			for( var known in variables.operation.parameters ){
				found[ known.name ] = known.hasDefault;
			}
			if( variables.isBoxLang ){
				try{
					for( var declared in arguments.target[ variables.operation.methodName ].getArguments() ){
						found[ declared.name().getName() ] = declared.hasDefaultValue();
					}
				} catch( any e ){
				}
			}
			variables.defaulted = found;
		}
		return variables.defaulted[ arguments.parameter.name ] ?: false;
	}

	/**
	 * What a parameter or property typed `cfType` receives for a value graphql-java coerced:
	 * input beans for structs and lists of them, and a date for text when it is typed date
	 * (Lucee leaves text in a date-typed argument as it is).
	 */
	private any function valueFor( required any value, required string cfType, required string sdlType ){
		var hydrated = hydrate( arguments.value, arguments.cfType, arguments.sdlType );
		if( listFindNoCase( "date,datetime", arguments.cfType ) && variables.textClass.isInstance( hydrated ) && isDate( hydrated ) ){
			return parseDateTime( hydrated );
		}
		return hydrated;
	}

	/**
	 * @cfType The parameter's or property's CFML type: "Widget", "Widget[]", "array"...
	 * @sdlType Its GraphQL type where an annotation stated one ("[TagInput!]"), else "": how a
	 *          list typed plain `array` is known to hold input beans.
	 */
	private any function hydrate( required any value, required string cfType, required string sdlType ){
		if( isArray( arguments.value ) ){
			var itemModel = right( arguments.cfType, 2 ) == "[]"
				? inputModelFor( left( arguments.cfType, len( arguments.cfType ) - 2 ) )
				: inputModelNamed( reReplace( arguments.sdlType, "[\[\]!\s]", "", "all" ) );
			if( structIsEmpty( itemModel ) ){
				return arguments.value;
			}
			var items = [];
			for( var i = 1; i <= arrayLen( arguments.value ); i++ ){
				if( !arrayIsDefined( arguments.value, i ) ){
					arrayAppend( items, javaCast( "null", "" ) );
				} else if( isStruct( arguments.value[ i ] ) ){
					arrayAppend( items, beanFrom( arguments.value[ i ], itemModel ) );
				} else {
					arrayAppend( items, arguments.value[ i ] );
				}
			}
			return items;
		}

		if( isStruct( arguments.value ) && !isValid( "component", arguments.value ) ){
			var model = inputModelFor( arguments.cfType );
			return structIsEmpty( model ) ? arguments.value : beanFrom( arguments.value, model );
		}

		return arguments.value;
	}

	private struct function inputModelFor( required string cfType ){
		var simpleName = listLast( arguments.cfType, "." );
		if( structKeyExists( variables.models, simpleName ) && len( variables.models[ simpleName ].inputName ) ){
			return variables.models[ simpleName ];
		}
		return {};
	}

	private struct function inputModelNamed( required string inputName ){
		if( !len( arguments.inputName ) ){
			return {};
		}
		for( var simpleName in variables.models ){
			if( variables.models[ simpleName ].inputName == arguments.inputName ){
				return variables.models[ simpleName ];
			}
		}
		return {};
	}

	/**
	 * A key given as null is set to null; a key left out isn't touched. A string for a
	 * property typed date becomes a date.
	 */
	private any function beanFrom( required struct values, required struct model ){
		var bean      = variables.classFiles.build( arguments.model.classPath, "input" );
		// structKeyExists() is false for a key whose value is null
		var givenKeys = structKeyArray( arguments.values );

		for( var property in variables.classFiles.propertiesOf( arguments.model.meta ) ){
			if( !arrayContainsNoCase( givenKeys, property.name ) || !structKeyExists( bean, "set" & property.name ) ){
				continue;
			}
			var given = structKeyExists( arguments.values, property.name ) ? arguments.values[ property.name ] : javaCast( "null", "" );
			if( isNull( given ) ){
				setToNull( bean, property.name );
				continue;
			}
			invoke( bean, "set" & property.name, [ valueFor( given, property.type, property.annotations.graphqlInputField ?: "" ) ] );
		}
		return bean;
	}

	/**
	 * A generated setter turns down a null on Lucee and ACF (its argument is required), so the
	 * property is cleared in the bean's own variables scope instead, the way the engine keeps it.
	 */
	private void function setToNull( required any bean, required string propertyName ){
		try{
			invoke( arguments.bean, "set" & arguments.propertyName, [ javaCast( "null", "" ) ] );
		} catch( any e ){
			// a UDF (not a closure) mixed into the bean runs in the bean's own scope
			arguments.bean.__coldboxGraphQLClear = variables.clearOwnProperty;
			arguments.bean.__coldboxGraphQLClear( arguments.propertyName );
			structDelete( arguments.bean, "__coldboxGraphQLClear" );
		}
	}

	/** Mixed into an input bean by setToNull(); never called on this component itself. */
	public void function clearOwnProperty( required string propertyName ){
		structDelete( variables, arguments.propertyName );
	}

}
