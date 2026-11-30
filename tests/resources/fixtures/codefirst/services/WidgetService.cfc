component extends="fixtures.codefirst.support.BaseService" {

	variables.beans = new fixtures.Beans();

	/**
	 * One widget by id.
	 * @graphqlQuery
	 */
	fixtures.codefirst.models.Widget function widget( required numeric id graphqlType="ID!" ){
		return variables.beans.make( "fixtures.codefirst.models.Widget", {
			id           : arguments.id,
			name         : "Widget #arguments.id#",
			price        : 9.5,
			stock        : 3,
			active       : true,
			status       : "ACTIVE",
			maker        : variables.beans.make( "fixtures.codefirst.models.Maker", { name : "Acme" } ),
			tags         : [ variables.beans.make( "fixtures.codefirst.models.Tag", { label : "new" } ) ],
			passwordHash : "hunter2",
			createdAt    : parseDateTime( "2026-01-31T09:30:00Z" )
		} );
	}

	/**
	 * @graphqlQuery
	 * @graphqlReturns [Widget!]!
	 */
	array function widgets( numeric limit = 2 ){
		var found = [];
		for( var i = 1; i <= arguments.limit; i++ ){
			arrayAppend( found, widget( i ) );
		}
		return found;
	}

	/** @graphqlQuery */
	string function whoAmI( any context, any env ){
		return arguments.context.user & " asked for " & arguments.env.getField().getName();
	}

	/**
	 * @graphqlMutation
	 * @graphqlReturns String!
	 */
	string function saveWidget( required fixtures.codefirst.models.Widget input ){
		var tags = arguments.input.getTags();
		return arrayToList( [
			listLast( getMetadata( arguments.input ).name, "." ),
			arguments.input.getName(),
			isNull( arguments.input.getMaker() ) ? "no maker" : arguments.input.getMaker().getName(),
			isNull( tags ) ? "" : arrayToList( tags ),
			isNull( arguments.input.getStock() ) ? "no stock" : arguments.input.getStock()
		], "|" );
	}

	/** @graphqlMutation renameWidget */
	fixtures.codefirst.models.Widget function rename( required numeric id graphqlType="ID!", required string name ){
		var found = widget( arguments.id );
		found.setName( arguments.name );
		return found;
	}

	/**
	 * Widgets in one state.
	 * @status Which state.
	 * @deprecated Use widgets.
	 * @graphqlQuery
	 */
	string function widgetsByStatus( string status = "ACTIVE" graphqlType="Status", string order = "name", boolean reverse = false ){
		return arguments.status & " by " & arguments.order & ( arguments.reverse ? ", reversed" : "" );
	}

	/** @graphqlQuery */
	string function soldSince( required date since ){
		return arguments.since.toInstant().toString();
	}

	/**
	 * @graphqlQuery
	 * @graphqlReturns [Widget!]!
	 */
	array function fromMakers( required array makerIds graphqlType="[Int!]!" ){
		var found = [];
		for( var makerId in arguments.makerIds ){
			arrayAppend( found, variables.beans.make( "fixtures.codefirst.models.Widget", { id : makerId, name : "From #makerId#", makerId : makerId } ) );
		}
		return found;
	}

	/**
	 * @graphqlMutation
	 * @graphqlReturns [String!]!
	 */
	array function describeInput( required fixtures.codefirst.models.Widget input, struct args ){
		var labels  = [];
		var related = [];
		for( var label in arguments.input.getLabels() ?: [] ){
			arrayAppend( labels, listLast( getMetadata( label ).name, "." ) & ":" & label.getLabel() );
		}
		for( var tag in arguments.input.getRelated() ?: [] ){
			arrayAppend( related, listLast( getMetadata( tag ).name, "." ) & ":" & tag.getLabel() );
		}
		var soldAt = arguments.input.getSoldAt();
		var price  = arguments.input.getPrice();
		var status = arguments.input.getStatus();
		return [
			"labels: " & arrayToList( labels ),
			"related: " & arrayToList( related ),
			"soldAt: " & ( isNull( soldAt ) ? "none" : soldAt.toInstant().toString() ),
			"status: " & ( isNull( status ) ? "none" : status ),
			"price: " & ( isNull( price ) ? "null" : price ),
			"price given: " & ( arrayFindNoCase( structKeyArray( arguments.args.input ), "price" ) ? "true" : "false" ),
			"stock given: " & ( arrayFindNoCase( structKeyArray( arguments.args.input ), "stock" ) ? "true" : "false" )
		];
	}

	/** @graphqlQuery */
	string function tagged( string tag = lcase( "DEFAULT" ) ){
		return arguments.tag;
	}

	/** @graphqlQuery */
	string function echoed( string word ){
		return isNull( arguments.word ) ? "nothing" : arguments.word;
	}

	string function notExposed(){
		return "no";
	}

	private string function helper(){
		return "no";
	}

}
