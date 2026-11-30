/**
 * POST /graphql (configurable via the basePath module setting; route self-registered in
 * ModuleConfig.cfc's onLoad()). Accepts the standard GraphQL request body
 * { query, variables, operationName } and returns the standard GraphQL response shape
 * { data, errors }, errors left out when there are none.
 *
 * Validation errors and DataFetcher exceptions are captured by graphql-java into the
 * result's errors — the try/catch here is only a safety net for unexpected engine-level
 * failures.
 */
component {

	property name="graphQLService" inject="GraphQLService@coldbox-graphql";

	function execute( event, rc, prc ){
		var parsed = graphQLService.parseRequest( event.getHTTPContent() ?: "" );
		if( len( parsed.problem ) ){
			return renderGraphQLError( event, parsed.problem, 400 );
		}

		try{
			// the ColdBox event is the context: resolvers reach rc/prc/headers/session through it
			var result = graphQLService.execute(
				query          = parsed.query,
				queryVariables = parsed.variables,
				context        = event,
				operationName  = parsed.operationName
			);
		} catch( any e ){
			return renderGraphQLError( event, "GraphQL execution error: " & e.message, 500 );
		}

		var response = { "data" : result.data ?: javaCast( "null", "" ) };
		if( arrayLen( result.errors ) ){
			response[ "errors" ] = result.errors;
		}
		event.renderData( type = "json", data = response );
	}

	private void function renderGraphQLError( required any event, required string message, numeric statusCode = 400 ){
		arguments.event.renderData(
			type       = "json",
			statusCode = arguments.statusCode,
			data       = graphQLService.refusalOf( arguments.message )
		);
	}

}
