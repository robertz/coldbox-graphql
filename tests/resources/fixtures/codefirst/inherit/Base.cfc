component {

	/** @graphqlQuery */
	string function ping(){
		return "pong from " & listLast( getMetadata( this ).name, "." );
	}

}
