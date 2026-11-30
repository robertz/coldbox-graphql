/**
 * A small device.
 * @graphqlType
 * @graphqlInput
 * @graphqlCrud GizmoService
 */
component accessors="true" {

	/** @graphqlId */
	property name="id" type="numeric";

	property name="name" type="string" required="true";

}
