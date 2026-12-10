# Polylang Slug
- Contributors: grapplerulrich
- Requires at least: 3.9
- Tested up to: 4.9.6
- License: GPLv2 or later
- License URI: http://www.gnu.org/licenses/gpl-2.0.html
- Tags: polylang, single-slug

## Description

Allows same slug for multiple languages in Polylang.

This plugin is *not* being actively developed. I recommend using [Polylang Pro](https://polylang.pro/) instead as it has this feature and is actively being maintained.

## This fork

Maintained by the [Mudrava](https://github.com/Mudrava) organization. Version 0.3.0 fixes the query rewrite of the original 0.2.3 code for WordPress 7.x and adds a test suite. Upstream history and authorship are preserved; this fork exists because the original is unmaintained and the bug it carried broke every page of a live site after a WordPress core update.

### The fixed bug

The `query` filter of 0.2.3 rebuilt the `get_page_by_path()` SQL by concatenating regex groups without spaces and without using group 5. On WordPress 7.x, where that query gained an `ORDER BY` clause, the result fused the Polylang join clause into the where clause (`wp_posts.IDWHERE`) and dropped the ordering, producing invalid SQL and a 404 on every page except the home page. 0.3.0 keeps explicit spaces between the clauses, keeps the `ORDER BY` part, and returns the query untouched when its shape does not match the expected pattern.

### Tests

Unit regression test, no WordPress needed:

```sh
php tests/unit-query-filter.php
```

It pins the fixed behaviour and fails against the original 0.2.3 code, which is how the regression is proven caught.

End-to-end test on a Docker stand (WordPress 7.x, MySQL, Polylang, two pages with one slug in two languages):

```sh
tests/run-e2e.sh
```

Set `WP_IMAGE` to pin the WordPress image, `PLUGIN_FILE` to mount another plugin file (for example `fixtures/polylang-slug-0.2.3.php` to watch the test fail) and `KEEP_STACK=1` to leave the containers running for inspection. The Polylang zip is cached in `tests/cache/` (gitignored) because the wordpress.org plugins API is flaky.

Status of the two gates: the unit test is the deterministic proof and passes against the fixed code while failing against 0.2.3. The Docker stand was proven by hand end to end on WordPress 7.2 (both language URLs resolve to their own page with the identical slug), but the scripted run still trips over environment quirks in some docker setups (empty wp-cli output inside pipelines under `exec -T`), so treat a red scripted run there as "inspect the stand", not as a verdict on the plugin.

## Frequently Asked Questions

### What do I need to do to make this work?
Install the plugin and activate it and that is it. There is no settings page or visable output.

## Changelog

### 0.3.0 - 10 December 2026
* Fix query rewrite for WordPress 7.x: keep explicit spaces between the SELECT, FROM, JOIN, WHERE and ORDER BY clauses so the Polylang join clause no longer fuses into the where clause
* Keep the ORDER BY part of the query, which 0.2.3 silently dropped
* Return the query untouched when its shape does not match the expected pattern instead of rebuilding it from stale regex groups
* Add unit regression test and Docker end-to-end test stand

### 0.2.3 - 09 March 2022
* Fix comparison operator in version_compare() calls for PHP8 compatibility - props @chesio

### 0.2.2 - 20 May 2018
* Do not run of feeds
* Update composer.json license

### 0.2.1 - 24 January 2017
* Check that Polylang is activated

### 0.2.0 - 20 January 2016
* Support for Polylang 1.8
* Add better checks when the plugin should run
* Add filter to disable plugin on certain page `polylang_slug_disable`
* Removed WordPress dependency in composer.json
* Add better inline documentation

### 0.1.0 - 13 March 2015
* Initial release
