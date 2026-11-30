/**
 * The context an execution was given (the ColdBox event, for a request through the
 * handler), as a resolver, authorizer or type resolver sees it. It travels in graphql-java's
 * GraphQLContext under one key, since the single context object graphql-java used to carry
 * (ExecutionInput.context(), getContext()) is deprecated.
 */
component {

	variables.contextKey = "coldboxgraphql.context";

	string function key(){
		return variables.contextKey;
	}

	any function of( required any environment ){
		return arguments.environment.getGraphQlContext().get( variables.contextKey ) ?: "";
	}

}
