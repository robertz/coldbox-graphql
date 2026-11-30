component {

	this.name               = "coldboxGraphqlTestHarness";
	this.sessionManagement   = true;
	this.setClientCookies    = true;
	this.applicationTimeout  = createTimeSpan( 0, 1, 0, 0 );
	this.sessionTimeout      = createTimeSpan( 0, 1, 0, 0 );

	// Paths normalized (no ".." segments): ACF doesn't resolve those when listing a mapped directory.
	variables.harnessRoot = getDirectoryFromPath( getCurrentTemplatePath() );

	this.mappings[ "/testharness" ] = variables.harnessRoot;
	this.mappings[ "/coldbox" ]     = normalized( "../../../coldbox" );
	this.mappings[ "/testbox" ]     = normalized( "../../../testbox" );
	this.mappings[ "/specs" ]       = normalized( "../../../tests/specs" );
	// Parent of the module's own repo root, so ColdBox discovers the real module
	// directory directly (avoids a modules_app symlink, which breaks handler
	// discovery — Lucee canonicalizes symlinked paths when deriving dotted
	// invocation paths from a directory scan).
	this.mappings[ "/modroot" ]     = normalized( "../../../.." );
	this.mappings[ "/localmodules" ] = normalized( "../../../modules" );
	// Annotated classes, resolvers and schemas the code-first specs build their own services from.
	this.mappings[ "/fixtures" ]     = normalized( "../fixtures" );

	// Still required on Lucee/ACF — see ModuleConfig.cfc / README. cbjavaloader loads the
	// module's jars for everything except createDynamicProxy(), which has no per-call
	// classpath override and needs the classes on the real app classpath.
	this.javaSettings = {
		loadPaths               : [ normalized( "../../../lib" ) ],
		loadColdFusionClassPath : true,
		reloadOnChange          : false
	};

	private string function normalized( required string relativePath ){
		return createObject( "java", "java.io.File" ).init( variables.harnessRoot & arguments.relativePath ).getCanonicalPath();
	}

	function onApplicationStart(){
		application.cbBootstrap = new coldbox.system.Bootstrap(
			COLDBOX_CONFIG_FILE   = "",
			COLDBOX_APP_ROOT_PATH = getDirectoryFromPath( getCurrentTemplatePath() ),
			COLDBOX_APP_MAPPING   = ""
		);
		application.cbBootstrap.loadColdbox();
		return true;
	}

	function onRequestStart( targetPage ){
		if( structKeyExists( url, "fwreinit" ) ){
			application.cbBootstrap.loadColdbox();
		}
		application.cbBootstrap.onRequestStart( arguments.targetPage );
		return true;
	}

}
