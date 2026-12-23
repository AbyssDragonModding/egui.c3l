<*
 The inline Rust `#[test]`s of the eframe crate, each ported under the name of its Rust test function.
 Platform-neutral (no window or renderer is opened). Some are also covered, under other names, by
 eframe_api_test.c3.

 Not ported:
 - epi.rs `try_get_value_stored_none`: stores `None::<u32>` through serde/RON and reads it back as
   `Option<Option<u32>>`; the C3 storage stores plain bool/integer/float/enum/String values and has no
   serialized `Option` type.
 - native/glow_integration.rs `context_attributes_end_with_compatibility_profile`,
   `create_first_context_stops_at_first_success`,
   `create_first_context_tries_every_fallback_and_returns_last_error`: they test the glutin
   `ContextAttributes` fallback list of eframe's glutin integration; the C3 glow path creates its OpenGL
   context through the GLFW / SDL3 window backends (their own version list), there is no glutin.
*>
module eframe_rust_test;
import eframe, eframe::web, std::collections::list, std::os::env;

// ---------------------------------------------------------------------------
// eframe/src/epi.rs

<* Rust: the test module's `MemoryStorage(HashMap<String, String>)`. *>
struct MemoryStorage (eframe::Storage)
{
	List{String} keys;
	List{String} values;
}

fn String? MemoryStorage.get_string(&self, String key) @dynamic
{
	foreach (i, k : self.keys) if (k == key) return self.values[i];
	return eframe::NO_SUCH_KEY~;
}

fn void MemoryStorage.set_string(&self, String key, String value) @dynamic
{
	foreach (i, k : self.keys)
	{
		if (k == key)
		{
			self.values[i].free(mem);
			self.values[i] = value.copy(mem);
			return;
		}
	}
	self.keys.push(key.copy(mem));
	self.values.push(value.copy(mem));
}

fn void MemoryStorage.remove_string(&self, String key) @dynamic
{
	foreach (i, k : self.keys)
	{
		if (k != key) continue;
		k.free(mem);
		self.values[i].free(mem);
		self.keys.remove_at(i);
		self.values.remove_at(i);
		return;
	}
}

fn void? MemoryStorage.flush(&self) @dynamic {}

<* Rust: `MemoryStorage::default()`. *>
fn void MemoryStorage.init(&self)
{
	self.keys.init(mem);
	self.values.init(mem);
}

fn void MemoryStorage.free(&self)
{
	foreach (k : self.keys) k.free(mem);
	foreach (v : self.values) v.free(mem);
	self.keys.free();
	self.values.free();
}

fn void try_get_value_missing_key() @test
{
	MemoryStorage storage;
	storage.init();
	defer storage.free();
	// A missing key is not an error (Rust: `Ok(None)`): it is NO_SUCH_KEY, not INVALID_VALUE.
	assert(@catch(eframe::try_get_value(&storage, "missing", uint)) == eframe::NO_SUCH_KEY,
		"a missing key should not be an error");
	assert(@catch(eframe::get_value(&storage, "missing", uint)) == eframe::NO_SUCH_KEY);
}

fn void try_get_value_valid_value() @test
{
	MemoryStorage storage;
	storage.init();
	defer storage.free();
	eframe::set_value(&storage, "value", 42u);
	assert(eframe::try_get_value(&storage, "value", uint)!! == 42);
	assert(eframe::get_value(&storage, "value", uint)!! == 42);
}

fn void try_get_value_invalid_value() @test
{
	MemoryStorage storage;
	storage.init();
	defer storage.free();
	foreach (value : (String[]){ "(", "\"not a number\"" })
	{
		storage.set_string("value", value);
		assert(@catch(eframe::try_get_value(&storage, "value", uint)) == eframe::INVALID_VALUE, "%s", value);
		assert(@catch(eframe::get_value(&storage, "value", uint)) == eframe::NO_SUCH_KEY);
		assert(storage.get_string("value")!! == value);
	}
}

// ---------------------------------------------------------------------------
// eframe/src/native/file_storage.rs

<*
 The data dir of `directories::ProjectDirs::from("", "", app_id)`, which Rust compares `storage_dir` with:
 Linux `$XDG_DATA_HOME` (if absolute) or `~/.local/share`, joined with the app id lowercased without whitespace;
 macOS `~/Library/Application Support/` + the app id with whitespace replaced by '-';
 Windows the roaming app data folder + `\<app_id>\data`.
*>
fn String? directories_storage_dir(String app_id)
{
	DString id;
	id.init(tmem);
	$switch:
		$case env::WIN32:
			String appdata = env::tget_var("APPDATA")!;
			return string::tformat("%s\\%s\\data", appdata, app_id);
		$case env::DARWIN:
			foreach (c : app_id) id.append_char(c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' ? '-' : c);
			return string::tformat("%s/Library/Application Support/%s", env::tget_var("HOME")!, id.str_view());
		$case env::ANDROID:
			return NOT_FOUND~;
		$default:
			foreach (c : app_id)
			{
				if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f') continue;
				id.append_char(c.to_lower());
			}
			String? xdg = env::tget_var("XDG_DATA_HOME");
			if (try xdg && xdg.starts_with("/")) return string::tformat("%s/%s", xdg, id.str_view());
			return string::tformat("%s/.local/share/%s", env::tget_var("HOME")!, id.str_view());
	$endswitch
}

fn void storage_path_matches_directories() @test
{
	foreach (app_id : (String[]){ "MyApp", "My App", "my_app", "my-app", "My.App", "my/app", "my:app", `my\app` })
	{
		String? expected = directories_storage_dir(app_id);
		String? actual = eframe::storage_dir(app_id, tmem);
		if (catch expected)
		{
			assert(@catch(actual), "%s", app_id);
			continue;
		}
		assert(actual!! == expected, "%s: %s != %s", app_id, actual!!, expected);
	}
}

// ---------------------------------------------------------------------------
// eframe/src/web/backend.rs

<* Is `map` exactly `entries` (key, single value) pairs, in key order (Rust: compared with a `BTreeMap`)? *>
fn bool query_map_is(List{eframe::QueryEntry}* map, String[2][] entries)
{
	if (map.len() != entries.len) return false;
	// A BTreeMap is sorted by key.
	foreach (want : entries)
	{
		bool found = false;
		foreach (e : *map)
		{
			if (e.key != want[0]) continue;
			if (e.values.len() != 1 || e.values[0] != want[1]) return false;
			found = true;
		}
		if (!found) return false;
	}
	for (sz i = 1; i < map.len(); i++) if ((*map)[i - 1].key.compare_to((*map)[i].key) >= 0) return false;
	return true;
}

fn void test_parse_query() @test => @pool()
{
	List{eframe::QueryEntry} m = web::parse_query_map("", tmem);
	assert(m.len() == 0);
	m = web::parse_query_map("foo", tmem);
	assert(query_map_is(&m, { { "foo", "" } }));
	m = web::parse_query_map("foo=bar", tmem);
	assert(query_map_is(&m, { { "foo", "bar" } }));
	m = web::parse_query_map("foo=bar&baz=42", tmem);
	assert(query_map_is(&m, { { "foo", "bar" }, { "baz", "42" } }));
	m = web::parse_query_map("foo&baz=42", tmem);
	assert(query_map_is(&m, { { "foo", "" }, { "baz", "42" } }));
	m = web::parse_query_map("foo&baz&&", tmem);
	assert(query_map_is(&m, { { "foo", "" }, { "baz", "" } }));
	m = web::parse_query_map("badger=data.rrd%3Fparam1%3Dfoo%26param2%3Dbar&mushroom=snake", tmem);
	assert(query_map_is(&m, { { "badger", "data.rrd?param1=foo&param2=bar" }, { "mushroom", "snake" } }));
}

// ---------------------------------------------------------------------------
// eframe/src/web/web_logger.rs

fn void test_shorten_file_path() @test
{
	String[2][] cases = {
		{
			"/Users/emilk/.cargo/registry/src/github.com-1ecc6299db9ec823/tokio-1.24.1/src/runtime/runtime.rs",
			"tokio-1.24.1/src/runtime/runtime.rs",
		},
		{ "crates/rerun/src/main.rs", "rerun/src/main.rs" },
		{
			"/rustc/d5a82bbd26e1ad8b7401f6a718a9c57c96905483/library/core/src/ops/function.rs",
			"core/src/ops/function.rs",
		},
		{ "/weird/path/file.rs", "/weird/path/file.rs" },
	};
	foreach (c : cases) assert(web::shorten_file_path(c[0]) == c[1], "%s", c[0]);
}
