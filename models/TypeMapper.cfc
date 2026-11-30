/**
 * Maps a CFML type name (a property's, a parameter's, a return type's) to a GraphQL type
 * name. `models` is every annotated class, keyed by its simple name:
 * { typeName, inputName, enumName } with "" for the ones a class isn't.
 */
component {

	variables.builtIn = {
		"string"   : "String",
		"boolean"  : "Boolean",
		"integer"  : "Int",
		"int"      : "Int",
		"numeric"  : "Float",
		"float"    : "Float",
		"double"   : "Float",
		"long"     : "Long",
		"date"     : "DateTime",
		"datetime" : "DateTime"
	};
	variables.models = {};

	function init( required struct models ){
		variables.models = arguments.models;
		return this;
	}

	/**
	 * @cfType As the metadata gives it: "numeric", "Widget", "models.Widget", "Widget[]".
	 * @forInput True for an argument or an input's field: a bean then maps to its input.
	 * @where Names the property or function in the error for a type that has no mapping.
	 * @overrideAnnotation The annotation that states the type explicitly, for that error.
	 */
	string function nameFor( required string cfType, required boolean forInput, required string where, required string overrideAnnotation ){
		var typeName = trim( arguments.cfType );

		if( right( typeName, 2 ) == "[]" ){
			return "[" & nameFor( left( typeName, len( typeName ) - 2 ), arguments.forInput, arguments.where, arguments.overrideAnnotation ) & "!]";
		}
		if( structKeyExists( variables.builtIn, typeName ) ){
			return variables.builtIn[ typeName ];
		}

		var simpleName = listLast( typeName, "." );
		if( structKeyExists( variables.models, simpleName ) ){
			var model = variables.models[ simpleName ];
			// an enum's values are strings: the engine would refuse one for a parameter or property typed as the class
			if( len( model.enumName ) ){
				throw(
					type    = "ColdboxGraphQL.ConfigurationException",
					message = "#arguments.where# is typed as the enum #model.enumName#. Type it string and state the GraphQL type with #arguments.overrideAnnotation#."
				);
			}
			if( arguments.forInput && len( model.inputName ) ){
				return model.inputName;
			}
			if( !arguments.forInput && len( model.typeName ) ){
				return model.typeName;
			}
			throw(
				type    = "ColdboxGraphQL.ConfigurationException",
				message = "#arguments.where# uses #simpleName# as an #arguments.forInput ? 'input' : 'output'#, but that class isn't marked #arguments.forInput ? '@graphqlInput' : '@graphqlType'#."
			);
		}

		throw(
			type    = "ColdboxGraphQL.ConfigurationException",
			message = "#arguments.where# has type '#typeName#', which has no GraphQL equivalent. State it with #arguments.overrideAnnotation#."
		);
	}

}
