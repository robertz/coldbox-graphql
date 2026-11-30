component {

	/** @graphqlQuery */
	string function ping(){
		return "base";
	}

	/** @graphqlQuery */
	string function who(){
		return listLast( getMetadata( this ).name, "." );
	}

}
