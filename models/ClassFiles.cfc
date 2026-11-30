/**
 * Finds, describes and instantiates the classes the code-first schema is made from.
 *
 * Classes are named by dotted component path ("models.beans.Widget"), the way WireBox and
 * createObject() name them. Metadata is read without instantiating the class, then made
 * engine-neutral (see classOf()): Lucee and Adobe ColdFusion fold every annotation, doc
 * comment tags included, into the metadata's own keys; BoxLang's getClassMetadata() keeps
 * them under `annotations` and `documentation`. Either way the result is
 *
 *   { name, simpleName, annotations, hint, extends,
 *     properties : [ { name, type, required, annotations, hint } ],
 *     functions  : [ { name, access, returnType, annotations, hint,
 *                      parameters : [ { name, type, required, hasDefault, hasLiteralDefault, default, annotations, hint } ] } ] }
 *
 * with annotation values as strings ("" for one given without a value).
 */
component {

	variables.wirebox         = "";
	variables.instanceFactory = "";
	variables.isBoxLang       = structKeyExists( server, "boxlang" );
	variables.isAdobe         = !variables.isBoxLang && findNoCase( "ColdFusion", server.coldfusion.productName ) > 0;
	variables.sourceCache     = {};
	variables.metadataCache   = {};
	variables.frameworkRoots  = [ "lucee.Component", "WEB-INF.cftags.component", "railo.Component" ];
	// the only doc comment tags and attributes read as annotations
	variables.annotationName  = "^(graphql[A-Za-z]*|deprecated)$";

	/**
	 * @wirebox The injector services, resolvers and input beans are built through by default.
	 * @instanceFactory settings.instanceFactory, ( classPath, meta, kind ) => instance, or "" for WireBox.
	 */
	function init( required any wirebox, any instanceFactory = "" ){
		variables.wirebox         = arguments.wirebox;
		variables.instanceFactory = arguments.instanceFactory;
		return this;
	}

	/**
	 * An instance for the module's own use: from the app's factory when it gave one, else WireBox.
	 *
	 * @kind "service" and "resolver" (built once, kept) or "input" (built per argument).
	 */
	any function build( required string classPath, required string kind ){
		if( isSimpleValue( variables.instanceFactory ) ){
			return variables.wirebox.getInstance( arguments.classPath );
		}
		var instance = variables.instanceFactory( arguments.classPath, metadataOf( arguments.classPath ), arguments.kind );
		if( isNull( instance ) || !isObject( instance ) ){
			throw(
				type    = "ColdboxGraphQL.ConfigurationException",
				message = "instanceFactory returned no instance for the #arguments.kind# #arguments.classPath#."
			);
		}
		return instance;
	}

	/**
	 * A {Type}Resolver instance, or "" when there's no such class.
	 *
	 * Through WireBox, a missing class and a resolver whose own dependency is missing throw
	 * the same exception type. Only the first (its message names this class) means "no
	 * resolver": anything else is rethrown, so a broken resolver isn't quietly skipped.
	 */
	any function resolverFor( required string classPath ){
		if( !isSimpleValue( variables.instanceFactory ) ){
			return classExists( arguments.classPath ) ? build( arguments.classPath, "resolver" ) : "";
		}
		try{
			return variables.wirebox.getInstance( arguments.classPath );
		} catch( "Injector.InstanceNotFoundException" e ){
			if( !findNoCase( "'" & arguments.classPath & "'", e.message ) && !findNoCase( "[" & arguments.classPath & "]", e.message ) ){
				rethrow;
			}
		}
		return "";
	}

	boolean function classExists( required string classPath ){
		var filePath = expandPath( "/" & replace( arguments.classPath, ".", "/", "all" ) );
		if( fileExists( filePath & ".cfc" ) || ( variables.isBoxLang && fileExists( filePath & ".bx" ) ) ){
			return true;
		}
		try{
			metadataOf( arguments.classPath );
			return true;
		} catch( any e ){
			return false;
		}
	}

	/** A class's properties, its parents' first; a child's redeclaration replaces the parent's in place. */
	array function propertiesOf( required struct meta ){
		return inheritedMembers( arguments.meta, "properties" );
	}

	/** A class's functions, its parents' first; an override replaces the parent's in place. */
	array function functionsOf( required struct meta ){
		return inheritedMembers( arguments.meta, "functions" );
	}

	/**
	 * What @graphqlRequires asks of one member: its own annotation, even when empty, else
	 * the class's. A class's annotations aren't handed down to its children, so the class's
	 * is looked for up through its parents, and the nearest applies.
	 *
	 * @return { guarded, requirement }
	 */
	struct function requirementOf( required struct memberAnnotations, required struct classMeta ){
		if( structKeyExists( arguments.memberAnnotations, "graphqlRequires" ) ){
			return { "guarded" : true, "requirement" : arguments.memberAnnotations.graphqlRequires };
		}
		var guardClass = arguments.classMeta;
		while( !structIsEmpty( guardClass ) && !structKeyExists( guardClass.annotations, "graphqlRequires" ) ){
			guardClass = guardClass.extends;
		}
		return structIsEmpty( guardClass )
			? { "guarded" : false, "requirement" : "" }
			: { "guarded" : true, "requirement" : guardClass.annotations.graphqlRequires };
	}

	/** Names of every class the given one descends from, nearest first. */
	array function ancestorNamesOf( required struct meta ){
		var names  = [];
		var parent = arguments.meta.extends;
		while( !structIsEmpty( parent ) ){
			arrayAppend( names, parent.name );
			parent = parent.extends;
		}
		return names;
	}

	private array function inheritedMembers( required struct meta, required string kind ){
		var members = structIsEmpty( arguments.meta.extends ) ? [] : inheritedMembers( arguments.meta.extends, arguments.kind );
		for( var declared in arguments.meta[ arguments.kind ] ){
			var member = duplicate( declared );
			member[ "declaredIn" ] = arguments.meta.name;
			var at = 0;
			for( var i = 1; i <= arrayLen( members ); i++ ){
				if( members[ i ].name == member.name ){
					at = i;
					break;
				}
			}
			if( at ){
				members[ at ] = member;
			} else {
				arrayAppend( members, member );
			}
		}
		return members;
	}

	/**
	 * Dotted paths of every class under the given packages (recursively), or of the class an
	 * entry names. An entry is a dotted package ("models.beans"), a path from the app root
	 * or a mapping ("/models/beans"), or an absolute directory inside the app root.
	 */
	array function under( required array configuredPaths, required string settingName ){
		var found = [];
		for( var rawPath in arguments.configuredPaths ){
			var package   = packageOf( rawPath, arguments.settingName );
			var directory = reReplace( expandPath( "/" & replace( package, ".", "/", "all" ) ), "[\\/]+$", "" );

			if( directoryExists( directory ) ){
				var files = directoryList( directory, true, "path", variables.isBoxLang ? "*.cfc|*.bx" : "*.cfc" );
				arraySort( files, "textnocase" );
				var prefixes = [ directory, createObject( "java", "java.io.File" ).init( directory ).getCanonicalPath() ];
				for( var filePath in files ){
					var relative = "";
					for( var prefix in prefixes ){
						if( left( filePath, len( prefix ) ) == prefix ){
							relative = mid( filePath, len( prefix ) + 2, len( filePath ) );
							break;
						}
					}
					if( !len( relative ) ){
						throw(
							type    = "ColdboxGraphQL.ConfigurationException",
							message = "Couldn't work out the component path of #filePath# under #arguments.settingName# entry #rawPath#."
						);
					}
					arrayAppend( found, package & "." & listChangeDelims( reReplace( relative, "\.(cfc|bx)$", "" ), ".", "/\" ) );
				}
			} else if( fileExists( directory & ".cfc" ) || ( variables.isBoxLang && fileExists( directory & ".bx" ) ) ){
				arrayAppend( found, package );
			} else {
				throw(
					type    = "ColdboxGraphQL.ConfigurationException",
					message = "Configured #arguments.settingName# entry does not exist: " & rawPath & " (resolved to " & directory & ")"
				);
			}
		}
		return found;
	}

	private string function packageOf( required string rawPath, required string settingName ){
		var entry = reReplace( trim( arguments.rawPath ), "\.(cfc|bx)$", "" );
		if( !find( "/", entry ) && !find( "\", entry ) ){
			return entry;
		}
		// a path from the app root or a mapping
		var mapped = reReplace( expandPath( entry ), "[\\/]+$", "" );
		if( directoryExists( mapped ) || fileExists( mapped & ".cfc" ) || fileExists( mapped & ".bx" ) ){
			if( !directoryExists( entry ) && !fileExists( entry & ".cfc" ) && !fileExists( entry & ".bx" ) ){
				return listChangeDelims( entry, ".", "/\" );
			}
		}
		// an absolute directory, which has to lie inside the app root to have a component path
		var appRoot  = reReplace( expandPath( "/" ), "[\\/]+$", "" );
		var absolute = reReplace( entry, "[\\/]+$", "" );
		if( left( absolute, len( appRoot ) ) == appRoot && len( absolute ) > len( appRoot ) ){
			return listChangeDelims( mid( absolute, len( appRoot ) + 2, len( absolute ) ), ".", "/\" );
		}
		if( directoryExists( mapped ) || fileExists( mapped & ".cfc" ) || fileExists( mapped & ".bx" ) ){
			return listChangeDelims( entry, ".", "/\" );
		}
		throw(
			type    = "ColdboxGraphQL.ConfigurationException",
			message = "Configured #arguments.settingName# entry does not exist: " & arguments.rawPath,
			detail  = "Give a dotted package (models.beans), a path from the app root or a mapping (/models/beans), or a directory inside the app root."
		);
	}

	struct function metadataOf( required string classPath ){
		if( !structKeyExists( variables.metadataCache, arguments.classPath ) ){
			var raw = variables.isBoxLang ? getClassMetadata( arguments.classPath ) : getComponentMetadata( arguments.classPath );
			variables.metadataCache[ arguments.classPath ] = classOf( raw );
		}
		return variables.metadataCache[ arguments.classPath ];
	}

	/** The engine-neutral metadata of a value that is a class instance. */
	struct function metadataOfInstance( required any instance ){
		return metadataOf( getMetadata( arguments.instance ).name );
	}

	private struct function classOf( required struct raw ){
		var name   = arguments.raw.fullname ?: ( arguments.raw.name ?: "" );
		var notes  = notesOf( arguments.raw );
		var parent = arguments.raw.extends ?: {};
		var described = {
			"name"        : name,
			"simpleName"  : listLast( name, "." ),
			"annotations" : notes.annotations,
			"hint"        : notes.hint,
			"properties"  : [],
			"functions"   : [],
			"extends"     : {}
		};

		// properties and functions alphabetically, since Lucee lists them that way and BoxLang
		// in declaration order: the generated SDL is then the same on every engine
		var propertyNames   = [];
		var propertiesByName = {};
		for( var property in arguments.raw.properties ?: [] ){
			arrayAppend( propertyNames, property.name );
			propertiesByName[ property.name ] = property;
		}
		arraySort( propertyNames, "textnocase" );
		for( var propertyName in propertyNames ){
			arrayAppend( described.properties, propertyOf( propertiesByName[ propertyName ] ) );
		}

		var functionNames = [];
		var functionsByName = {};
		for( var fn in arguments.raw.functions ?: [] ){
			arrayAppend( functionNames, fn.name );
			functionsByName[ fn.name ] = fn;
		}
		arraySort( functionNames, "textnocase" );
		for( var functionName in functionNames ){
			arrayAppend( described.functions, functionOf( functionsByName[ functionName ], arguments.raw.path ?: "" ) );
		}

		if( isStruct( parent ) && !structIsEmpty( parent ) ){
			var parentName = parent.fullname ?: ( parent.name ?: "" );
			if( len( parentName ) && !arrayContainsNoCase( variables.frameworkRoots, parentName ) ){
				described.extends = classOf( parent );
			}
		}
		return described;
	}

	private struct function propertyOf( required struct raw ){
		var notes    = notesOf( arguments.raw );
		var required = arguments.raw.required ?: "";
		if( isStruct( arguments.raw.annotations ?: "" ) && !( isSimpleValue( required ) && len( required ) ) ){
			required = arguments.raw.annotations.required ?: "";
		}
		return {
			"name"        : arguments.raw.name,
			"type"        : isSimpleValue( arguments.raw.type ?: "" ) && len( arguments.raw.type ?: "" ) ? arguments.raw.type : "any",
			"required"    : isSimpleValue( required ) && isBoolean( required ) && required,
			"annotations" : notes.annotations,
			"hint"        : notes.hint
		};
	}

	/** @sourcePath The declaring class's file, where ACF's defaults are checked. */
	private struct function functionOf( required struct raw, required string sourcePath ){
		var notes      = notesOf( arguments.raw );
		var parameters = [];
		for( var parameter in arguments.raw.parameters ?: [] ){
			arrayAppend( parameters, parameterOf( parameter, arguments.sourcePath, arguments.raw.name ) );
		}
		return {
			"name"        : arguments.raw.name,
			"access"      : arguments.raw.access ?: "public",
			"returnType"  : arguments.raw.returnType ?: "any",
			"annotations" : notes.annotations,
			"hint"        : notes.hint,
			"parameters"  : parameters
		};
	}

	/**
	 * Lucee gives a default as text, "[runtime expression]" for one that isn't a literal. ACF
	 * gives an expression's value, evaluated once, so there a default counts as literal only
	 * when the source says so. BoxLang gives the value, and null both for none and for an
	 * expression: MethodDataFetcher asks the compiled function there.
	 */
	private struct function parameterOf( required struct raw, required string sourcePath, required string functionName ){
		var notes      = notesOf( arguments.raw );
		var given      = structKeyExists( arguments.raw, "default" ) ? arguments.raw.default : javaCast( "null", "" );
		var hasLiteral = !isNull( given ) && isSimpleValue( given ) && given != "[runtime expression]";
		if( hasLiteral && variables.isAdobe ){
			hasLiteral = literalInSource( arguments.sourcePath, arguments.functionName, arguments.raw.name );
		}
		return {
			"name"              : arguments.raw.name,
			"type"              : isSimpleValue( arguments.raw.type ?: "" ) && len( arguments.raw.type ?: "" ) ? arguments.raw.type : "any",
			"required"          : structKeyExists( arguments.raw, "required" ) && isBoolean( arguments.raw.required ) && arguments.raw.required,
			"hasDefault"        : !isNull( given ),
			"hasLiteralDefault" : hasLiteral,
			"default"           : hasLiteral ? given : "",
			"annotations"       : notes.annotations,
			"hint"              : notes.hint
		};
	}

	/**
	 * Whether a script function's source gives this parameter a plain literal default (a
	 * string without interpolation, a number or a boolean). A function written in tags, or
	 * not found, is taken at the metadata's word.
	 */
	private boolean function literalInSource( required string sourcePath, required string functionName, required string parameterName ){
		var signature = signatureOf( arguments.sourcePath, arguments.functionName );
		if( !len( signature ) ){
			return true;
		}
		var found = reFindNoCase( "(^|[\s,(])" & arguments.parameterName & "\s*=\s*", signature, 1, true );
		if( !found.pos[ 1 ] ){
			return false;
		}
		var defaultText = mid( signature, found.pos[ 1 ] + found.len[ 1 ], len( signature ) );
		return reFindNoCase( '^("[^"##]*"|''[^''##]*''|-?[0-9]+(\.[0-9]+)?|true|false|yes|no)(\s|,|$)', defaultText ) > 0;
	}

	/** The text between a script function's parentheses, or "" when it can't be found. */
	private string function signatureOf( required string sourcePath, required string functionName ){
		if( !len( arguments.sourcePath ) || !fileExists( arguments.sourcePath ) ){
			return "";
		}
		if( !structKeyExists( variables.sourceCache, arguments.sourcePath ) ){
			variables.sourceCache[ arguments.sourcePath ] = fileRead( arguments.sourcePath );
		}
		var source = variables.sourceCache[ arguments.sourcePath ];
		var found  = reFindNoCase( "function\s+" & arguments.functionName & "\s*\(", source, 1, true );
		if( !found.pos[ 1 ] ){
			return "";
		}
		var start = found.pos[ 1 ] + found.len[ 1 ];
		var depth = 1;
		var quote = "";
		for( var at = start; at <= len( source ); at++ ){
			var character = mid( source, at, 1 );
			if( len( quote ) ){
				if( character == quote ){
					quote = "";
				}
			} else if( character == '"' || character == "'" ){
				quote = character;
			} else if( character == "(" ){
				depth++;
			} else if( character == ")" ){
				depth--;
				if( !depth ){
					return mid( source, start, at - start );
				}
			}
		}
		return "";
	}

	/**
	 * The annotations and description of one class, property, function or parameter, from
	 * wherever the engine put them. A tag a doc comment holds on one line with its
	 * description ("When saved. @graphqlReadOnly") is left in the hint by Lucee: it is
	 * taken out of the text here.
	 *
	 * @return { annotations, hint }
	 */
	private struct function notesOf( required struct raw ){
		var annotations = {};
		addAnnotations( annotations, arguments.raw );
		if( isStruct( arguments.raw.annotations ?: "" ) ){
			addAnnotations( annotations, arguments.raw.annotations );
		}
		var hint = "";
		if( isStruct( arguments.raw.documentation ?: "" ) ){
			addAnnotations( annotations, arguments.raw.documentation );
			hint = arguments.raw.documentation.hint ?: "";
		}
		if( !isSimpleValue( hint ) || !len( hint ) ){
			hint = arguments.raw.hint ?: "";
		}
		return splitTags( isSimpleValue( hint ) ? hint : "", annotations );
	}

	private void function addAnnotations( required struct target, required struct source ){
		for( var key in arguments.source ){
			if( !reFindNoCase( variables.annotationName, key ) || structKeyExists( arguments.target, key ) ){
				continue;
			}
			var value = structKeyExists( arguments.source, key ) ? arguments.source[ key ] : "";
			if( isSimpleValue( value ) ){
				arguments.target[ key ] = annotationValue( value );
			}
		}
	}

	/**
	 * A tag or attribute given without a value reads as boolean true on Lucee, "yes" on ACF
	 * and "" on BoxLang: all become "". A value written the BoxLang annotation way,
	 * `( "[Tag!]" )`, is unwrapped.
	 */
	private string function annotationValue( required any value ){
		if( arguments.value.getClass().getName() == "java.lang.Boolean" ){
			return arguments.value ? "" : "false";
		}
		var text = trim( toString( arguments.value ) );
		if( text == "yes" || text == "true" ){
			return "";
		}
		if( reFind( '^\(\s*"(.*)"\s*\)$', text ) ){
			return reReplace( text, '^\(\s*"(.*)"\s*\)$', "\1" );
		}
		if( reFind( "^\(\s*'(.*)'\s*\)$", text ) ){
			return reReplace( text, "^\(\s*'(.*)'\s*\)$", "\1" );
		}
		return text;
	}

	private struct function splitTags( required string text, required struct annotations ){
		var at = reFind( "(^|\s)@[A-Za-z]", arguments.text );
		if( !at ){
			return { "annotations" : arguments.annotations, "hint" : trim( arguments.text ) };
		}
		var description = trim( left( arguments.text, at - 1 ) );
		var pieces      = listToArray( reReplace( mid( arguments.text, at, len( arguments.text ) ), "(^|\s+)@", chr( 30 ) & "@", "all" ), chr( 30 ) );
		for( var piece in pieces ){
			piece = trim( piece );
			if( !len( piece ) ){
				continue;
			}
			var tagName = reReplace( piece, "^@([A-Za-z0-9_]+).*$", "\1" );
			if( reFindNoCase( variables.annotationName, tagName ) ){
				if( !structKeyExists( arguments.annotations, tagName ) ){
					arguments.annotations[ tagName ] = annotationValue( mid( piece, len( tagName ) + 2, len( piece ) ) );
				}
			} else {
				description = trim( description & " " & piece );
			}
		}
		return { "annotations" : arguments.annotations, "hint" : description };
	}

}
