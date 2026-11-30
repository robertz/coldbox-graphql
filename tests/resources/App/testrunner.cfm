<cfscript>
	// Bundles listed here rather than through TestBox's directory option, which finds none on Adobe ColdFusion.
	bundles = directoryList( expandPath( "/specs" ), true, "name", "*Spec.cfc" ).map( function( fileName ){
		return "specs." & listFirst( fileName, "." );
	} );
	testbox = new testbox.system.TestBox( bundles = arrayToList( bundles ), reporter = "json" );
	writeOutput( testbox.run() );
</cfscript>
