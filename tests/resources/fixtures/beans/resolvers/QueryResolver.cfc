component {

	variables.beans = new fixtures.Beans();

	any function gadget(){
		return variables.beans.make( "fixtures.beans.resolvers.Gadget", {
			id     : 5,
			name   : "Sprocket",
			active : false,
			maker  : variables.beans.make( "fixtures.beans.resolvers.Maker", { name : "Acme" } ),
			parts  : [ { "sku" : "A1" }, { "sku" : "B2" } ]
		} );
	}

	any function gadgets(){
		return [
			variables.beans.make( "fixtures.beans.resolvers.Gadget", { id : 1, name : "One" } ),
			variables.beans.make( "fixtures.beans.resolvers.Gadget", { id : 2, name : "Two" } )
		];
	}

}
