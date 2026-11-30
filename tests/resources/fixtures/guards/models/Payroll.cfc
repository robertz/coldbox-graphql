/**
 * @graphqlType
 * @graphqlRequires admin
 */
component accessors="true" {

	property name="total" type="numeric";

	property name="period" type="string" graphqlRequires="user";

}
