#!/usr/bin/env bash
# End-to-end regression test for polylang-slug on a Docker test stand.
#
# Brings up WordPress + MySQL, installs Polylang and the plugin from this
# repository, creates two published pages that share one slug in two
# languages and checks that both front-end URLs resolve to their own page.
# The original 0.2.3 code fails this test on WordPress 7.x; the fixed code
# passes it.
#
# Usage: tests/run-e2e.sh
# Env:   WP_IMAGE    docker image for WordPress (default wordpress:7.2-php8.3-apache,
#                   falls back to wordpress:php8.3-apache)
#        PLUGIN_FILE plugin file to mount (default ../polylang-slug.php, i.e. the
#                   fixed plugin from this repository; point it at
#                   tests/fixtures/polylang-slug-0.2.3.php to watch the test fail)
#        KEEP_STACK  1 to leave containers running for inspection
set -euo pipefail
cd "$(dirname "$0")"

export WP_IMAGE="${WP_IMAGE:-wordpress:7.2-php8.3-apache}"
if ! docker pull "$WP_IMAGE" >/dev/null 2>&1; then
  export WP_IMAGE="wordpress:php8.3-apache"
  docker pull "$WP_IMAGE" >/dev/null 2>&1 || { echo "cannot pull any wordpress image"; exit 1; }
fi
echo "stand image: $WP_IMAGE"
echo "plugin under test: ${PLUGIN_FILE:-../polylang-slug.php}"

cleanup() {
  if [ "${KEEP_STACK:-0}" != "1" ]; then
    docker compose down -v --remove-orphans >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

docker compose up -d >/dev/null

echo "waiting for database credentials..."
for _ in $(seq 1 60); do
  if docker compose exec -T db mysql -uwp -pwp wordpress -e 'select 1' >/dev/null 2>&1; then break; fi
  sleep 2
done

W() { docker compose exec -T wp wp --allow-root "$@"; }

# wp-cli is not part of the official WordPress image, drop the phar in.
docker compose exec -T wp bash -c 'command -v wp >/dev/null 2>&1 || { curl -sS -o /usr/local/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar && chmod +x /usr/local/bin/wp; }'

# The image entrypoint copies the files and writes wp-config, but the install
# itself is a separate step; verify it instead of assuming.
echo "installing WordPress..."
for _ in 1 2 3 4 5; do
  W core is-installed >/dev/null 2>&1 && break
  W core install --url=http://localhost:8080 --title=Stand --admin_user=admin --admin_password=admin --admin_email=stand@example.test --skip-email >/dev/null 2>&1 || true
  sleep 3
done
W core is-installed >/dev/null 2>&1 || { echo "FAIL - WordPress could not be installed"; W core is-installed 2>&1 | head -3; exit 1; }

# Read the active_plugins option directly: the wp-cli table renderer proved
# unreliable inside this script's pipeline (empty output under exec -T), while
# the option read is a single deterministic echo.
active_plugin() {
  # active_plugins stores paths like "polylang/polylang.php", so match the
  # plugin directory prefix, not the bare name.
  local out
  out=$(W eval "echo (int) ( 1 === count( array_filter( (array) get_option( 'active_plugins', array() ), function ( \$p ) { return strpos( \$p, '$1/' ) === 0; } ) ) ) ? 1 : 0;" 2>/dev/null | tail -n 1)
  [ "$out" = "1" ]
}

# The plugins API of wordpress.org is flaky, so the Polylang zip is cached in
# tests/cache (gitignored) and installed from the local file.
mkdir -p cache
if [ ! -s cache/polylang.zip ]; then
  echo "downloading polylang.zip into tests/cache..."
  curl -fsSL --retry 5 --retry-delay 3 -o cache/polylang.zip.part https://downloads.wordpress.org/plugin/polylang.zip
  mv cache/polylang.zip.part cache/polylang.zip
fi

# Activation can lose a race with the container boot; verify the active state
# instead of trusting exit codes.
for _ in 1 2 3 4 5; do
  W plugin install /tmp/stand-cache/polylang.zip >/dev/null 2>&1 || true
  W plugin activate polylang >/dev/null 2>&1 || true
  if active_plugin polylang; then break; fi
  sleep 5
done
if ! active_plugin polylang; then
  echo "FAIL - polylang could not be activated"
  W plugin activate polylang 2>&1 | head -5
  exit 1
fi

for _ in 1 2 3 4 5; do
  W plugin activate polylang-slug >/dev/null 2>&1 || true
  if active_plugin polylang-slug; then break; fi
  sleep 5
done
if ! active_plugin polylang-slug; then
  echo "FAIL - polylang-slug could not be activated"
  W plugin activate polylang-slug 2>&1 | head -5
  exit 1
fi

# Two languages, directory-based URLs, pretty permalinks.
W eval '
$model = PLL()->model;
$model->languages->add( array( "code" => "en", "slug" => "en", "name" => "English", "locale" => "en_US" ) );
$model->languages->add( array( "code" => "ru", "slug" => "ru", "name" => "Русский", "locale" => "ru_RU" ) );
$model->languages->update_default( "en" );
PLL()->options["force_lang"] = 1;
PLL()->options["hide_default"] = false;
flush_rewrite_rules();
'
W rewrite structure '/%postname%/' >/dev/null
W eval 'flush_rewrite_rules();' >/dev/null

# Both pages start with unique temporary slugs. Once the languages are
# assigned, the English page takes test-page first and the Russian page takes
# it second: that second rename is the decisive cross-language collision, the
# case the plugin exists for, the wp_unique_post_slug filter must allow the
# same slug in two languages. A broken plugin makes core rename the second
# page to test-page-2 and the checks below fail.
EN_ID=$(W post create --post_type=page --post_title="Test page" --post_name=en-tmp --porcelain)
RU_ID=$(W post create --post_type=page --post_title="Тестовая страница" --post_name=ru-tmp --porcelain)
W eval "pll_set_post_language( $EN_ID, 'en' ); pll_set_post_language( $RU_ID, 'ru' );" >/dev/null
W post update "$EN_ID" --post_name=test-page >/dev/null
W post update "$RU_ID" --post_name=test-page >/dev/null
W post update "$EN_ID" --post_status=publish >/dev/null
W post update "$RU_ID" --post_status=publish >/dev/null

fail=0
check() {
  local path="$1" grep_str="$2" body code
  body=$(curl -sL -w '\n%{http_code}' "http://localhost:8080$path")
  code=$(echo "$body" | tail -n 1)
  body=$(echo "$body" | sed '$d')
  if [ "$code" != "200" ]; then
    echo "FAIL  - $path returned $code, expected 200"
    fail=1
    return
  fi
  # Herestring instead of a pipe: grep -q exits on the first match and under
  # pipefail the closed pipe would make echo fail and fake a negative result.
  if ! grep -q "$grep_str" <<< "$body"; then
    echo "FAIL  - $path does not contain '$grep_str'"
    fail=1
    return
  fi
  echo "ok    - $path -> 200 with '$grep_str'"
}

check "/en/test-page/" "Test page"
check "/ru/test-page/" "Тестовая страница"

SLUG_ROWS=$(W eval 'global $wpdb; echo (int) $wpdb->get_var( $wpdb->prepare( "SELECT COUNT(*) FROM {$wpdb->posts} WHERE post_name = %s", "test-page" ) );')
if [ "$SLUG_ROWS" != "2" ]; then
  echo "FAIL  - expected both pages to keep the slug test-page, found $SLUG_ROWS"
  fail=1
else
  echo "ok    - both pages share the slug test-page"
fi

if [ "$fail" = "0" ]; then
  echo "E2E PASSED"
else
  echo "E2E FAILED"
  exit 1
fi