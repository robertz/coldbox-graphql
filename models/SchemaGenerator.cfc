/**
 * Code-first schema: turns annotated classes into SDL, which GraphQLService merges with any
 * hand-written .graphqls files.
 *
 *   modelPaths   — a class marked @graphqlType and/or @graphqlInput becomes a type and/or an
 *                  input, a field per property, plus a field per function marked
 *                  @graphqlField (on the type only); @graphqlImplements( "Node" ) names
 *                  hand-written interfaces the type implements. One marked
 *                  @graphqlEnum( "A,B" ) becomes an enum.
 *   servicePaths — public functions marked @graphqlQuery or @graphqlMutation become fields of
 *                  Query or Mutation. A bean marked @graphqlCrud( "WidgetService" ) gets a
 *                  field for each of that service's get, list, save and delete.
 *
 * Annotations are read through ClassFiles, which makes them the same on every engine:
 * doc comment tags (@graphqlType), attributes (graphqlType="Widget") and, on BoxLang,
 * annotations (@graphqlType( "Widget" )) all count.
 */
component {

	// parameters of these names are filled in by MethodDataFetcher, not by the query
	variables.injectedParameters = [ "context", "env", "args" ];
	// parameters of a @graphqlCrud service's list() that become arguments of the list field
	variables.pagingParameters   = [ "limit", "offset" ];
	variables.namePattern        = "^[_A-Za-z][_0-9A-Za-z]*$";
	variables.classFiles         = "";
	variables.newline            = chr( 10 );
	variables.tab                = chr( 9 );

	function init( required any classFiles ){
		variables.classFiles = arguments.classFiles;
		return this;
	}

	/**
	 * @existingTypeNames Types and scalars the hand-written schema already declares.
	 *
	 * @return { sdl,
	 *           models : { SimpleName : { classPath, meta, typeName, inputName, enumName, enumValues } },
	 *           operations : [ { rootType, fieldName, classPath ("" = called on the field's source),
	 *                            methodName, parameters, meta, where, guarded, requirement,
	 *                            sdl (the field's line, when it isn't read off the function, else "") } ],
	 *           guards : { TypeName : { propertyName : { requirement, where } } } }
	 */
	struct function generate( required array modelPaths, required array servicePaths, required array existingTypeNames ){
		var models     = modelsIn( arguments.modelPaths );
		var mapper     = new TypeMapper( models );
		var operations = operationsIn( arguments.servicePaths );
		arrayAppend( operations, crudOperationsIn( models, arguments.servicePaths, operations ), true );
		var blocks     = [];
		// the arrays every block adds to, in a struct: ACF passes an array to a function as a copy
		var collected  = { "typeTexts" : [], "operations" : operations };
		var guards     = {};

		var modelNames = structKeyArray( models );
		arraySort( modelNames, "textnocase" );
		for( var simpleName in modelNames ){
			var model = models[ simpleName ];
			if( len( model.enumName ) ){
				arrayAppend( blocks, description( model.meta.hint, "" ) & "enum #model.enumName# {" & variables.newline & variables.tab & arrayToList( model.enumValues, variables.newline & variables.tab ) & variables.newline & "}" );
			}
			if( len( model.typeName ) ){
				arrayAppend( blocks, beanBlock( "type", model.typeName, model, mapper, false, collected, models, guards ) );
			}
			if( len( model.inputName ) ){
				arrayAppend( blocks, beanBlock( "input", model.inputName, model, mapper, true, collected, models, guards ) );
			}
		}

		operations = collected.operations;
		for( var rootType in [ "Query", "Mutation" ] ){
			var lines = [];
			for( var operation in operations ){
				if( operation.rootType != rootType ){
					continue;
				}
				arrayAppend(
					lines,
					len( operation.sdl )
						? operation.sdl
						: fieldLine( operation.meta, operation.fieldName, operation.where, mapper, operation.meta.annotations.graphqlReturns ?: "", collected, models )
				);
			}
			if( arrayLen( lines ) ){
				var keyword = arrayContainsNoCase( arguments.existingTypeNames, rootType ) ? "extend type" : "type";
				arrayAppend( blocks, "#keyword# #rootType# {" & variables.newline & arrayToList( lines, variables.newline ) & variables.newline & "}" );
			}
		}

		var sdl = arrayToList( blocks, variables.newline & variables.newline );
		for( var scalarName in [ "Long", "DateTime" ] ){
			var used = false;
			for( var typeText in collected.typeTexts ){
				if( reFind( "\b#scalarName#\b", typeText ) ){
					used = true;
					break;
				}
			}
			if( used && !arrayContainsNoCase( arguments.existingTypeNames, scalarName ) ){
				sdl = "scalar #scalarName#" & variables.newline & variables.newline & sdl;
			}
		}

		return { "sdl" : sdl, "models" : models, "operations" : operations, "guards" : guards };
	}

	private struct function modelsIn( required array modelPaths ){
		var models = {};
		for( var classPath in variables.classFiles.under( arguments.modelPaths, "modelPaths" ) ){
			var meta        = variables.classFiles.metadataOf( classPath );
			var annotations = meta.annotations;
			var isEnum      = structKeyExists( annotations, "graphqlEnum" );
			if( !structKeyExists( annotations, "graphqlType" ) && !structKeyExists( annotations, "graphqlInput" ) && !isEnum ){
				continue;
			}
			if( structKeyExists( models, meta.simpleName ) ){
				throw(
					type    = "ColdboxGraphQL.ConfigurationException",
					message = "Two annotated classes are named #meta.simpleName#: #models[ meta.simpleName ].classPath# and #classPath#. Types are found by a class's simple name, so one has to be renamed."
				);
			}
			if( isEnum && ( structKeyExists( annotations, "graphqlType" ) || structKeyExists( annotations, "graphqlInput" ) ) ){
				throw( type = "ColdboxGraphQL.ConfigurationException", message = "#meta.name# is marked @graphqlEnum, so it can't also be a type or an input." );
			}
			models[ meta.simpleName ] = {
				"classPath"  : classPath,
				"meta"       : meta,
				"typeName"   : structKeyExists( annotations, "graphqlType" ) ? ( len( annotations.graphqlType ) ? annotations.graphqlType : meta.simpleName ) : "",
				"inputName"  : structKeyExists( annotations, "graphqlInput" ) ? ( len( annotations.graphqlInput ) ? annotations.graphqlInput : meta.simpleName & "Input" ) : "",
				"enumName"   : isEnum ? meta.simpleName : "",
				"enumValues" : isEnum ? enumValuesOf( meta ) : []
			};
		}
		return models;
	}

	private array function enumValuesOf( required struct meta ){
		var values = listToArray( arguments.meta.annotations.graphqlEnum, ", " );
		var valid  = arrayLen( values ) > 0;
		for( var value in values ){
			if( !reFind( variables.namePattern, value ) ){
				valid = false;
			}
		}
		if( !valid ){
			throw(
				type    = "ColdboxGraphQL.ConfigurationException",
				message = "#arguments.meta.name#: @graphqlEnum needs its values as a list of names, such as @graphqlEnum ACTIVE,PAUSED."
			);
		}
		return values;
	}

	/**
	 * A field may be claimed by more than one scanned class: a parent and the children that
	 * inherit its function, or that override it with the annotation repeated. It goes to the
	 * most-derived of them, so the child's instance is the one called. Two claimants where
	 * neither descends from the other is an error.
	 */
	private array function operationsIn( required array servicePaths ){
		var claims     = {};
		var claimOrder = [];
		for( var classPath in variables.classFiles.under( arguments.servicePaths, "servicePaths" ) ){
			var meta = variables.classFiles.metadataOf( classPath );
			for( var fn in variables.classFiles.functionsOf( meta ) ){
				for( var rootType in [ "Query", "Mutation" ] ){
					if( !structKeyExists( fn.annotations, "graphql" & rootType ) ){
						continue;
					}
					var where = "#meta.name#.#fn.name#()";
					if( fn.access != "public" ){
						throw( type = "ColdboxGraphQL.ConfigurationException", message = "#where# is marked @graphql#rootType# but isn't public." );
					}
					var fieldName = len( fn.annotations[ "graphql" & rootType ] ) ? fn.annotations[ "graphql" & rootType ] : fn.name;
					var claimKey  = rootType & "." & fieldName;
					if( !structKeyExists( claims, claimKey ) ){
						claims[ claimKey ] = [];
						arrayAppend( claimOrder, claimKey );
					}
					arrayAppend( claims[ claimKey ], {
						"className" : meta.name,
						"ancestors" : variables.classFiles.ancestorNamesOf( meta ),
						"operation" : operationOf( rootType, fieldName, classPath, fn, meta, where )
					} );
				}
			}
		}

		var operations = [];
		for( var claimKey in claimOrder ){
			var claimants = claims[ claimKey ];
			var chosen    = {};
			for( var candidate in claimants ){
				var descendsFromAll = true;
				for( var other in claimants ){
					if( other.className != candidate.className && !arrayContainsNoCase( candidate.ancestors, other.className ) ){
						descendsFromAll = false;
						break;
					}
				}
				if( descendsFromAll ){
					chosen = candidate.operation;
					break;
				}
			}
			if( structIsEmpty( chosen ) ){
				throw(
					type    = "ColdboxGraphQL.ConfigurationException",
					message = "#claimKey# is declared twice: by #claimants[ 1 ].operation.where# and #claimants[ 2 ].operation.where#."
				);
			}
			arrayAppend( operations, chosen );
		}
		return operations;
	}

	/**
	 * A bean marked @graphqlCrud( "WidgetService" ) gets a field for each function of that name
	 * the service has: get( id ), list(), save( bean ), delete( id ). The service is a class
	 * under servicePaths, found by its simple name. The id is the bean's @graphqlId property.
	 * Fields are named widget, widgets, saveWidget and deleteWidget unless
	 * @graphqlCrudNames( "list=people" ) says otherwise.
	 *
	 * @declared The operations the services' own annotations gave, to refuse a clash with.
	 */
	private array function crudOperationsIn( required struct models, required array servicePaths, required array declared ){
		var generated = [];
		var services  = {};
		var crudBeans = [];
		for( var simpleName in arguments.models ){
			if( structKeyExists( arguments.models[ simpleName ].meta.annotations, "graphqlCrud" ) ){
				arrayAppend( crudBeans, simpleName );
			}
		}
		if( !arrayLen( crudBeans ) ){
			return generated;
		}
		arraySort( crudBeans, "textnocase" );

		for( var classPath in variables.classFiles.under( arguments.servicePaths, "servicePaths" ) ){
			var serviceMeta = variables.classFiles.metadataOf( classPath );
			if( structKeyExists( services, serviceMeta.simpleName ) ){
				arrayAppend( services[ serviceMeta.simpleName ].alsoAt, classPath );
			} else {
				services[ serviceMeta.simpleName ] = { "classPath" : classPath, "meta" : serviceMeta, "alsoAt" : [] };
			}
		}

		for( var simpleName in crudBeans ){
			var model       = arguments.models[ simpleName ];
			var serviceName = trim( model.meta.annotations.graphqlCrud );
			if( !len( model.typeName ) ){
				throw( type = "ColdboxGraphQL.ConfigurationException", message = "#model.meta.name# is marked @graphqlCrud, which needs @graphqlType as well." );
			}
			if( !structKeyExists( services, serviceName ) ){
				throw(
					type    = "ColdboxGraphQL.ConfigurationException",
					message = "#model.meta.name# is marked @graphqlCrud( ""#serviceName#"" ), but no class of that name is under servicePaths."
				);
			}
			if( arrayLen( services[ serviceName ].alsoAt ) ){
				throw(
					type    = "ColdboxGraphQL.ConfigurationException",
					message = "#model.meta.name# is marked @graphqlCrud( ""#serviceName#"" ), but two classes of that name are under servicePaths: #services[ serviceName ].classPath# and #services[ serviceName ].alsoAt[ 1 ]#. The service is found by its simple name, so one has to be renamed."
				);
			}
			var idProperties = [];
			for( var property in variables.classFiles.propertiesOf( model.meta ) ){
				if( structKeyExists( property.annotations, "graphqlId" ) ){
					arrayAppend( idProperties, property );
				}
			}
			if( arrayLen( idProperties ) != 1 ){
				throw(
					type    = "ColdboxGraphQL.ConfigurationException",
					message = "#model.meta.name# is marked @graphqlCrud, which needs exactly one @graphqlId property to get and delete by."
				);
			}

			var idName   = idProperties[ 1 ].name;
			var service  = services[ serviceName ];
			var baseName = lcase( left( model.typeName, 1 ) ) & mid( model.typeName, 2, len( model.typeName ) );
			var names    = crudNamesOf( model, { "get" : baseName, "list" : baseName & "s", "save" : "save" & model.typeName, "delete" : "delete" & model.typeName } );
			var shapes   = {
				"get"    : { "rootType" : "Query", "argument" : idName, "sdl" : "( #idName#: ID! ): #model.typeName#" },
				"list"   : { "rootType" : "Query", "argument" : "", "sdl" : ": [#model.typeName#!]!" },
				"save"   : { "rootType" : "Mutation", "argument" : "input", "sdl" : "( input: #model.inputName#! ): #model.typeName#" },
				"delete" : { "rootType" : "Mutation", "argument" : idName, "sdl" : "( #idName#: ID! ): Boolean" }
			};

			for( var crudName in [ "get", "list", "save", "delete" ] ){
				var fn = functionNamed( variables.classFiles.functionsOf( service.meta ), crudName );
				if( structIsEmpty( fn ) || fn.access != "public" || ( crudName == "save" && !len( model.inputName ) ) ){
					continue;
				}
				var shape     = shapes[ crudName ];
				var where     = "#service.meta.name#.#fn.name#() for #model.meta.name#";
				var operation = operationOf( shape.rootType, names[ crudName ], service.classPath, fn, service.meta, where );
				var claimed   = [];
				for( var other in arguments.declared ){
					if( other.rootType == operation.rootType && other.fieldName == operation.fieldName ){
						arrayAppend( claimed, other );
					}
				}
				for( var other in generated ){
					if( other.rootType == operation.rootType && other.fieldName == operation.fieldName ){
						arrayAppend( claimed, other );
					}
				}
				if( arrayLen( claimed ) ){
					throw(
						type    = "ColdboxGraphQL.ConfigurationException",
						message = "#operation.rootType#.#operation.fieldName# is declared twice: by #claimed[ 1 ].where# and #where#."
					);
				}
				operation.parameters = crudName == "list" ? listParametersOf( fn ) : crudParametersOf( fn, shape.argument, crudName == "save" ? simpleName : "", where );
				operation.sdl        = variables.tab & operation.fieldName & ( crudName == "list" ? pagingArgumentsOf( fn, arguments.models ) : "" ) & shape.sdl;
				arrayAppend( generated, operation );
			}
		}
		return generated;
	}

	private struct function functionNamed( required array functions, required string name ){
		for( var fn in arguments.functions ){
			if( fn.name == arguments.name ){
				return fn;
			}
		}
		return {};
	}

	/**
	 * The service function's parameters, its first real one told which GraphQL argument fills
	 * it (the service may call it anything) and, for save, typed as the bean so the input
	 * arrives as one.
	 */
	private array function crudParametersOf( required struct fn, required string argumentName, required string beanType, required string where ){
		var parameters = duplicate( arguments.fn.parameters );
		var at         = 0;
		for( var i = 1; i <= arrayLen( parameters ); i++ ){
			if( !arrayContainsNoCase( variables.injectedParameters, parameters[ i ].name ) ){
				at = i;
				break;
			}
		}
		if( !at ){
			throw( type = "ColdboxGraphQL.ConfigurationException", message = "#arguments.where# needs a parameter to receive #arguments.argumentName#." );
		}
		parameters[ at ].argumentName = arguments.argumentName;
		if( len( arguments.beanType ) ){
			parameters[ at ].type = arguments.beanType;
		}
		var kept = [];
		for( var i = 1; i <= arrayLen( parameters ); i++ ){
			if( i == at || arrayContainsNoCase( variables.injectedParameters, parameters[ i ].name ) ){
				arrayAppend( kept, parameters[ i ] );
			}
		}
		return kept;
	}

	/** list()'s parameters the query can fill: those named limit and offset. */
	private array function listParametersOf( required struct fn ){
		var kept = [];
		for( var parameter in duplicate( arguments.fn.parameters ) ){
			if( arrayContainsNoCase( variables.injectedParameters, parameter.name ) || arrayContainsNoCase( variables.pagingParameters, parameter.name ) ){
				arrayAppend( kept, parameter );
			}
		}
		return kept;
	}

	/**
	 * `( limit: Int, offset: Int )` for those of the two list() declares, in its order, or ""
	 * for neither. Required and defaulted ones are non-null, as any argument's are.
	 */
	private string function pagingArgumentsOf( required struct fn, required struct models ){
		var texts = [];
		for( var parameter in arguments.fn.parameters ){
			if( !arrayContainsNoCase( variables.pagingParameters, parameter.name ) ){
				continue;
			}
			var defaultText = defaultOf( parameter, "Int", arguments.models );
			arrayAppend( texts, parameter.name & ": Int" & ( parameter.required || len( defaultText ) ? "!" : "" ) & defaultText );
		}
		return arrayLen( texts ) ? "( " & arrayToList( texts, ", " ) & " )" : "";
	}

	private struct function crudNamesOf( required struct model, required struct names ){
		for( var pair in listToArray( arguments.model.meta.annotations.graphqlCrudNames ?: "", "," ) ){
			var operationName = trim( listFirst( pair, "=" ) );
			var fieldName     = trim( listRest( pair, "=" ) );
			if( !structKeyExists( arguments.names, operationName ) || !reFind( variables.namePattern, fieldName ) ){
				throw(
					type    = "ColdboxGraphQL.ConfigurationException",
					message = "#arguments.model.meta.name#: @graphqlCrudNames takes get, list, save and delete, each with a field name, such as @graphqlCrudNames list=people."
				);
			}
			arguments.names[ operationName ] = fieldName;
		}
		return arguments.names;
	}

	private struct function operationOf( required string rootType, required string fieldName, required string classPath, required struct fn, required struct classMeta, required string where ){
		var guard = variables.classFiles.requirementOf( arguments.fn.annotations, arguments.classMeta );
		return {
			"rootType"    : arguments.rootType,
			"fieldName"   : arguments.fieldName,
			"classPath"   : arguments.classPath,
			"methodName"  : arguments.fn.name,
			"parameters"  : arguments.fn.parameters,
			"meta"        : arguments.fn,
			"where"       : arguments.where,
			"guarded"     : guard.guarded,
			"requirement" : guard.requirement,
			"sdl"         : ""
		};
	}

	private string function beanBlock(
		required string keyword,
		required string name,
		required struct model,
		required any mapper,
		required boolean forInput,
		required struct collected,
		required struct models,
		required struct guards
	){
		var lines = [];
		if( !arguments.forInput ){
			arguments.guards[ arguments.name ] = {};
		}
		var meta = arguments.model.meta;
		for( var property in variables.classFiles.propertiesOf( meta ) ){
			var annotations = property.annotations;
			if( structKeyExists( annotations, "graphqlIgnore" )
				|| ( arguments.forInput && structKeyExists( annotations, "graphqlReadOnly" ) )
				|| ( !arguments.forInput && structKeyExists( annotations, "graphqlWriteOnly" ) ) ){
				continue;
			}
			var where     = "#meta.name#.#property.name#";
			var fieldType = "";
			if( arguments.forInput && len( annotations.graphqlInputField ?: "" ) ){
				fieldType = annotations.graphqlInputField;
			} else if( len( annotations.graphqlField ?: "" ) ){
				fieldType = annotations.graphqlField;
			} else {
				fieldType = structKeyExists( annotations, "graphqlId" )
					? "ID"
					: arguments.mapper.nameFor( property.type, arguments.forInput, where, arguments.forInput ? "@graphqlInputField" : "@graphqlField" );
				if( property.required ){
					fieldType &= "!";
				}
			}
			arrayAppend( arguments.collected.typeTexts, fieldType );
			var guard = variables.classFiles.requirementOf( annotations, meta );
			if( !arguments.forInput && guard.guarded ){
				arguments.guards[ arguments.name ][ property.name ] = { "requirement" : guard.requirement, "where" : where };
			}
			arrayAppend(
				lines,
				description( property.hint, variables.tab ) & variables.tab & property.name & ": " & fieldType
					& ( arguments.forInput ? "" : deprecation( annotations ) )
			);
		}

		if( !arguments.forInput ){
			for( var fn in variables.classFiles.functionsOf( meta ) ){
				if( !structKeyExists( fn.annotations, "graphqlField" ) ){
					continue;
				}
				var fnWhere = "#meta.name#.#fn.name#()";
				if( fn.access != "public" ){
					throw( type = "ColdboxGraphQL.ConfigurationException", message = "#fnWhere# is marked @graphqlField but isn't public." );
				}
				arrayAppend( lines, fieldLine( fn, fn.name, fnWhere, arguments.mapper, fn.annotations.graphqlField, arguments.collected, arguments.models ) );
				arrayAppend( arguments.collected.operations, operationOf( arguments.name, fn.name, "", fn, meta, fnWhere ) );
			}
		}

		if( !arrayLen( lines ) ){
			throw(
				type    = "ColdboxGraphQL.ConfigurationException",
				message = "#meta.name# would make #arguments.keyword# #arguments.name# with no fields."
			);
		}
		var implemented = arguments.forInput ? [] : listToArray( meta.annotations.graphqlImplements ?: "", ", &" );
		return description( meta.hint, "" ) & "#arguments.keyword# #arguments.name#"
			& ( arrayLen( implemented ) ? " implements " & arrayToList( implemented, " & " ) : "" ) & " {" & variables.newline & arrayToList( lines, variables.newline ) & variables.newline & "}";
	}

	/**
	 * One field made from a function: `name( arguments ): Type`, with its description and
	 * deprecation. Arguments go one to a line when any of them has a description.
	 *
	 * @statedReturn The return type when an annotation gave it verbatim, else "".
	 */
	private string function fieldLine(
		required struct fn,
		required string fieldName,
		required string where,
		required any mapper,
		required string statedReturn,
		required struct collected,
		required struct models
	){
		var described    = false;
		var sdlArguments = [];
		for( var parameter in arguments.fn.parameters ){
			if( arrayContainsNoCase( variables.injectedParameters, parameter.name ) ){
				continue;
			}
			var argumentType = len( parameter.annotations.graphqlType ?: "" )
				? parameter.annotations.graphqlType
				: arguments.mapper.nameFor( parameter.type, true, "#arguments.where#'s parameter #parameter.name#", "graphqlType=""..."" on the parameter" ) & ( parameter.required ? "!" : "" );
			arrayAppend( arguments.collected.typeTexts, argumentType );
			described = described || len( parameter.hint ) > 0;
			// with a default the argument is non-null: it can be left out, but a null can't
			// reach a parameter that has a default, so the schema refuses it
			var defaultText = defaultOf( parameter, argumentType, arguments.models );
			if( len( defaultText ) && right( argumentType, 1 ) != "!" ){
				argumentType &= "!";
			}
			arrayAppend( sdlArguments, { "description" : parameter.hint, "text" : parameter.name & ": " & argumentType & defaultText } );
		}

		var returnType = len( arguments.statedReturn )
			? arguments.statedReturn
			: arguments.mapper.nameFor( arguments.fn.returnType, false, "#arguments.where#'s return", "@graphqlReturns" );
		arrayAppend( arguments.collected.typeTexts, returnType );

		var argumentText = "";
		if( arrayLen( sdlArguments ) && described ){
			var argumentLines = [];
			for( var sdlArgument in sdlArguments ){
				arrayAppend( argumentLines, description( sdlArgument.description, variables.tab & variables.tab ) & variables.tab & variables.tab & sdlArgument.text );
			}
			argumentText = "(" & variables.newline & arrayToList( argumentLines, variables.newline ) & variables.newline & variables.tab & ")";
		} else if( arrayLen( sdlArguments ) ){
			var argumentTexts = [];
			for( var sdlArgument in sdlArguments ){
				arrayAppend( argumentTexts, sdlArgument.text );
			}
			argumentText = "( " & arrayToList( argumentTexts, ", " ) & " )";
		}

		return description( arguments.fn.hint, variables.tab )
			& variables.tab & arguments.fieldName & argumentText & ": " & returnType
			& deprecation( arguments.fn.annotations );
	}

	/**
	 * ` = value` for an optional parameter whose default is a plain literal that suits its
	 * GraphQL type; "" otherwise, and then the function's own default applies when the
	 * argument is left out, as it does either way.
	 */
	private string function defaultOf( required struct parameter, required string argumentType, required struct models ){
		if( arguments.parameter.required || !arguments.parameter.hasLiteralDefault || find( "[", arguments.argumentType ) ){
			return "";
		}
		var value    = arguments.parameter.default;
		var baseType = reReplace( arguments.argumentType, "[!\s]", "", "all" );
		switch( baseType ){
			case "String":
			case "ID":
				return " = " & quoted( toString( value ) );
			case "Boolean":
				return isBoolean( value ) && !isNumeric( value ) ? " = " & ( value ? "true" : "false" ) : "";
			case "Int":
				return isNumeric( value ) && int( value ) == value ? " = " & int( value ) : "";
			case "Float":
				return isNumeric( value ) ? " = " & value : "";
		}
		for( var simpleName in arguments.models ){
			var model = arguments.models[ simpleName ];
			if( model.enumName == baseType && arrayContains( model.enumValues, toString( value ) ) ){
				return " = " & value;
			}
		}
		return "";
	}

	/** From @graphqlDeprecated, or a doc comment's @deprecated line. */
	private string function deprecation( required struct annotations ){
		if( !structKeyExists( arguments.annotations, "graphqlDeprecated" ) && !structKeyExists( arguments.annotations, "deprecated" ) ){
			return "";
		}
		var reason = trim( arguments.annotations.graphqlDeprecated ?: ( arguments.annotations.deprecated ?: "" ) );
		return len( reason ) ? " @deprecated( reason: #quoted( reason )# )" : " @deprecated";
	}

	/** A GraphQL string literal. */
	private string function quoted( required string text ){
		var escaped = replace( replace( arguments.text, "\", "\\", "all" ), '"', '\"', "all" );
		escaped = replace( replace( replace( escaped, chr( 13 ), "\r", "all" ), chr( 10 ), "\n", "all" ), chr( 9 ), "\t", "all" );
		return '"' & escaped & '"';
	}

	/**
	 * A block string. A `"""` inside is escaped; text ending in a quote or a backslash gets a
	 * space after it, or it would run into the closing delimiter.
	 */
	private string function description( required string text, required string indent ){
		var body = replace( trim( arguments.text ), '"""', '\"""', "all" );
		if( !len( body ) ){
			return "";
		}
		if( right( body, 1 ) == '"' || right( body, 1 ) == "\" ){
			body &= " ";
		}
		return arguments.indent & '"""' & body & '"""' & variables.newline;
	}

}
