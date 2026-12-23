<*
 Tests of eframe::Storage / FileStorage (persistence) and egui::Memory save/load. Headless, no renderer needed:

   c3c compile-test src/emath/*.c3 src/ecolor/*.c3 src/epaint/*.c3 src/epaint/text/*.c3 src/egui/*.c3 src/egui/*/*.c3 src/raw_window_handle/*.c3 src/eframe/*.c3 src/egui_win32/*.c3 tests/eframe_storage_test.c3
 (use src/egui_x11/*.c3 on Linux, src/egui_cocoa/*.c3 on macOS instead of egui_win32).
*>
module eframe_storage_test @test;
import eframe, egui, emath, std::io, std::os::env;

enum Mode : char
{
	OFF,
	ON,
	AUTO,
}

fn void round_trip_values()
{
	eframe::FileStorage s;
	s.init();
	defer s.free();
	eframe::set_value(&s, "int", -42);
	eframe::set_value(&s, "uint", 7u);
	eframe::set_value(&s, "float", 0.25f);
	eframe::set_value(&s, "double", 2.5);
	eframe::set_value(&s, "bool", true);
	eframe::set_value(&s, "enum", Mode.AUTO);
	eframe::set_value(&s, "string", "hello");

	eframe::FileStorage t;
	t.init();
	defer t.free();
	t.parse(s.to_text(tmem));
	assert(t.len() == 7);
	assert(eframe::get_value(&t, "int", int)!! == -42);
	assert(eframe::get_value(&t, "uint", uint)!! == 7);
	assert(eframe::get_value(&t, "float", float)!! == 0.25f);
	assert(eframe::get_value(&t, "double", double)!! == 2.5);
	assert(eframe::get_value(&t, "bool", bool)!! == true);
	assert(eframe::get_value(&t, "enum", Mode)!! == AUTO);
	assert(eframe::get_value(&t, "string", String)!! == "hello");
	assert(!@ok(eframe::get_value(&t, "missing", int)));
	assert(!@ok(eframe::get_value(&t, "string", int)));   // does not parse
	t.remove_string("int");
	assert(!@ok(t.get_string("int")));
}

<* The storage allocates its entries and location with the allocator given to `init`, keeps it across `load_from`, and gives everything back on `free`. *>
fn void storage_uses_its_allocator()
{
	TrackingAllocator tracker;
	tracker.init(mem);
	defer tracker.free();
	eframe::FileStorage s;
	s.init(allocator: &tracker);
	s.set_string("a", "1");
	s.set_string("a", "2");   // replaces the value
	s.set_string("b", "3");
	s.remove_string("b");
	@pool()
	{
		assert(s.to_text(tmem) == "a=2\n");
	};
	assert(tracker.allocation_count() > 0);
	s.free();
	assert(tracker.allocation_count() == 0, "%d allocations left", tracker.allocation_count());
	s.init(allocator: &tracker);
	s.load_from("");   // memory only: no file
	s.set_string("c", "4");
	s.free();
	assert(tracker.allocation_count() == 0, "load_from kept the allocator: %d allocations left", tracker.allocation_count());
}

fn void escaping()
{
	eframe::FileStorage s;
	s.init();
	defer s.free();
	String key = "a=b\\c\nd";
	String value = "line 1\nline 2\r\nx=y\\z=";
	s.set_string(key, value);
	String text = s.to_text(tmem);
	assert(text.index_of_char('\n')!! == text.len - 1, "one line per entry");

	eframe::FileStorage t;
	t.init();
	defer t.free();
	t.parse(text);
	assert(t.len() == 1);
	assert(t.get_string(key)!! == value);
}

fn void file_round_trip_and_missing_file()
{
	String dir = env::tget_var(env::WIN32 ? "TEMP" : "TMPDIR") ?? "/tmp";
	String file = string::tformat("%s%seframe_storage_test_%d.ron", dir, env::WIN32 ? "\\" : "/", 12345);
	(void)file::delete(file);

	eframe::FileStorage s;
	s.init();
	defer s.free();
	s.load_from(file);   // missing file: empty
	assert(s.len() == 0);
	s.set_string("name", "Ferris");
	eframe::set_value(&s, "age", 42);
	s.flush()!!;
	assert(!s.dirty);

	eframe::FileStorage t;
	t.init();
	defer t.free();
	t.load_from(file);
	assert(t.get_string("name")!! == "Ferris");
	assert(eframe::get_value(&t, "age", int)!! == 42);
	(void)file::delete(file);
}

<* `to_text(mem)` gives a block `.free(mem)` takes, also for an empty storage. *>
fn void to_text_can_be_freed()
{
	eframe::FileStorage s;
	s.init();
	defer s.free();
	String empty = s.to_text(mem);
	assert(empty.len == 0);
	empty.free(mem);
	s.set_string("key", "a\nb");
	String text = s.to_text(mem);
	assert(text == "key=a\\nb\n", "%s", text);
	text.free(mem);
}

fn void memory_save_load()
{
	Memory m;
	m.init();
	defer m.free();
	Id win = id::new("my window");
	Id header = id::new("my header");
	m.areas.states.set(win, { .pivot_pos = { 120, 80 }, .size = { 300, 200 }, .has_size = true });
	CollapsingState* cs = m.data.get_or_default(header, CollapsingState);
	*cs = { .initialized = true, .open = true };
	PanelState* ps = m.data.get_or_default(id::new("side"), PanelState);
	*ps = { .initialized = true, .size = 240 };
	String text = m.save_to_string(tmem);

	Memory n;
	n.init();
	defer n.free();
	n.load(text);
	AreaState* st = n.areas.get(win);
	assert(st != null);
	assert(st.pivot_pos.x == 120 && st.pivot_pos.y == 80);
	assert(st.size.x == 300 && st.size.y == 200 && st.has_size);
	CollapsingState* cs2 = n.data.get(header, CollapsingState);
	assert(cs2 != null && cs2.initialized && cs2.open);
	PanelState* ps2 = n.data.get(id::new("side"), PanelState);
	assert(ps2 != null && ps2.size == 240);
	n.load("garbage\narea x 1 2\n");   // malformed lines are skipped
}

struct MemoryStorage (eframe::Storage)
{
	String key;
	String value;
	int flushes;
}
fn String? MemoryStorage.get_string(&self, String key) @dynamic
{
	if (key == self.key) return self.value;
	return eframe::NO_SUCH_KEY~;
}
fn void MemoryStorage.set_string(&self, String key, String value) @dynamic
{
	self.key.free(mem);
	self.value.free(mem);
	self.key = key.copy(mem);
	self.value = value.copy(mem);
}
fn void MemoryStorage.remove_string(&self, String key) @dynamic { if (key == self.key) { self.key.free(mem); self.key = {}; } }
fn void? MemoryStorage.flush(&self) @dynamic { self.flushes++; }

fn void custom_storage_backend()
{
	@pool()
	{
		MemoryStorage m;
		defer { m.key.free(mem); m.value.free(mem); }
		eframe::Storage s = &m;
		eframe::set_value(s, "age", 42);
		assert(eframe::get_value(s, "age", int)!! == 42);
		s.flush()!!;
		assert(m.flushes == 1);
		s.remove_string("age");
		assert(!@ok(s.get_string("age")));
	};
}
