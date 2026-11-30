component {

	function open(){
		return "come in";
	}

	/** @graphqlRequires admin */
	function locked(){
		return "the safe";
	}

	function account(){
		return { "owner" : "rob", "balance" : 12.5 };
	}

	function payroll(){
		return new fixtures.Beans().make( "fixtures.guards.models.Payroll", { total : 900, period : "May" } );
	}

	function staff(){
		return { "name" : "Sam" };
	}

	function whoami( any source, struct args, any context, any env ){
		return arguments.context.name;
	}

	function viaLoader( any source, struct args, any context, any env ){
		return arguments.env.getDataLoader( "names" ).load( 1 );
	}

	function legacy( any source, struct args, any context, any env ){
		var old = arguments.env.getContext();
		return !isNull( old ) && isStruct( old ) && ( old.name ?: "" ) == "rob";
	}

}
