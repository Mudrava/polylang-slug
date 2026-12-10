<?php
/**
 * Regression test for the query filter of polylang-slug.
 *
 * WordPress 7.x added an ORDER BY clause to get_page_by_path(). The original
 * 0.2.3 code rebuilt the query without spaces between the SQL clauses and
 * dropped the ORDER BY part, producing invalid SQL such as
 * "wp_posts.IDWHERE post_name IN (...)". This test pins the fixed behavior
 * without needing a WordPress installation.
 *
 * Run: php tests/unit-query-filter.php
 */

define( 'POLYLANG_VERSION', '3.9.3' );
$GLOBALS['wp_version'] = '7.2';

class PolylangSlugTestWpdb {
	public $posts = 'wp_posts';
}
$GLOBALS['wpdb'] = new PolylangSlugTestWpdb();

function add_action( ...$args ) {}
function add_filter( ...$args ) {}
function apply_filters( $tag, $value, ...$rest ) { return $value; }
function is_admin() { return false; }
function is_feed() { return false; }
function pll_current_language() { return 'en'; }
function pll_is_translated_post_type( $post_type ) { return true; }

class PolylangSlugTestPostModel {
	public function join_clause( $alias = '' ) {
		return ' INNER JOIN wp_term_relationships AS pll_tr ON pll_tr.object_id = wp_posts.ID';
	}
	public function where_clause( $lang = '' ) {
		return ' AND pll_tr.term_taxonomy_id IN (1, 2)';
	}
}
class PolylangSlugTestModel {
	public $post;
	public function __construct() { $this->post = new PolylangSlugTestPostModel(); }
}
class PolylangSlugTestRoot {
	public $model;
	public function __construct() { $this->model = new PolylangSlugTestModel(); }
}
function PLL() {
	static $root = null;
	if ( null === $root ) { $root = new PolylangSlugTestRoot(); }
	return $root;
}

require __DIR__ . '/../polylang-slug.php';

$failures = 0;
function check( $condition, $label ) {
	global $failures;
	if ( $condition ) {
		echo "ok    - $label\n";
	} else {
		$failures++;
		echo "FAIL  - $label\n";
	}
}

$query_with_order = "SELECT ID, post_name, post_parent, post_type FROM wp_posts WHERE post_name IN ('test-page') AND post_type IN ('page','attachment') ORDER BY post_status = 'publish' DESC, ID ASC";
$rebuilt = polylang_slug_filter_queries( $query_with_order );

check( str_contains( $rebuilt, 'wp_posts.ID WHERE' ), 'join clause and WHERE are separated by a space' );
check( ! str_contains( $rebuilt, 'IDWHERE' ), 'no fused IDWHERE fragment' );
check( str_contains( $rebuilt, 'ORDER BY post_status' ), 'ORDER BY clause is preserved' );
check( str_contains( $rebuilt, 'pll_tr.term_taxonomy_id IN (1, 2)' ), 'language WHERE clause is appended' );
check( ! preg_match( '/\)ORDER/', $rebuilt ), 'where clause and ORDER BY are separated by a space' );

$query_without_order = "SELECT ID, post_name, post_parent, post_type FROM wp_posts WHERE post_name IN ('test-page') AND post_type IN ('page','attachment')";
$rebuilt_no_order = polylang_slug_filter_queries( $query_without_order );

check( str_contains( $rebuilt_no_order, 'wp_posts.ID WHERE' ), 'no-ORDER query keeps clause separation' );
check( ! str_contains( $rebuilt_no_order, 'ORDER BY' ), 'no-ORDER query does not gain ORDER BY' );

$unrelated = "SELECT post_name FROM wp_posts WHERE post_name = 'other' LIMIT 1";
check( polylang_slug_filter_queries( $unrelated ) === $unrelated, 'unrelated query is returned untouched' );

echo $failures ? "\n$failures failure(s)\n" : "\nAll checks passed\n";
exit( $failures ? 1 : 0 );