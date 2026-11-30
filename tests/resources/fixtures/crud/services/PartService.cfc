component {

	array function list( numeric limit = 2, numeric offset, string ignored = "" ){
		var skip  = arguments.offset ?: 0;
		var found = [];
		for( var id = skip + 1; id <= min( skip + arguments.limit, 5 ); id++ ){
			arrayAppend( found, { "id" : id } );
		}
		return found;
	}

}
