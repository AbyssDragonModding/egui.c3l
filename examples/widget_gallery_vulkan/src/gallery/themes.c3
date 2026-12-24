<*
 The widget gallery's themes: two stylesheets (the styling framework, a C3 extension) loaded at run time from
 `themes/*.css`, with a copy of each embedded at compile time as a fallback.

 `GalleryThemes.load` looks for the file in each search directory in order (`add_dir`; the app adds `themes/`
 next to the exe, the project's `themes/` and `themes/` in the working directory) and uses the first one found.
 Without a file the embedded copy is used. A file that fails to parse keeps the previous sheet (or the embedded
 copy if there is none yet) and records the error, with its line and column, for the UI. The selected theme's file
 is watched (its modification time, every half second) and reloaded when it changes.
*>
module widget_gallery::themes;
import egui, std::io, std::io::file, std::time, std::collections::list;

<* The number of themes (besides "None", egui's own look). *>
const int THEME_COUNT = 2;

<* The theme names, as shown in the picker. *>
const String[THEME_COUNT] THEME_NAMES = { "Midnight", "Paper" };

<* The file name of each theme, looked for in the search directories. *>
const String[THEME_COUNT] THEME_FILES = { "midnight.css", "paper.css" };

<* The Midnight theme as it was at compile time (`themes/midnight.css`), used when the file can't be found. *>
const String MIDNIGHT_EMBEDDED = (String)$embed("../../themes/midnight.css");

<* The Paper theme as it was at compile time (`themes/paper.css`), used when the file can't be found. *>
const String PAPER_EMBEDDED = (String)$embed("../../themes/paper.css");

<* The embedded copy of each theme. *>
const String[THEME_COUNT] THEME_EMBEDDED = { MIDNIGHT_EMBEDDED, PAPER_EMBEDDED };

<* How often the selected theme's file is checked for changes, in seconds of input time. *>
const double THEME_POLL_INTERVAL = 0.5;

<* A directory searched for the theme files, and how the UI names it. *>
struct ThemeDir
{
	String path;    // owned
	String label;   // owned: e.g. "next to the exe"; the path when empty
}

<* One theme: its parsed sheet, where it came from, and the last load error. *>
struct GalleryTheme
{
	bool loaded;              // is `sheet` valid
	StyleSheet sheet;         // the parsed theme (borrowed by the Context while installed)
	bool from_file;           // `sheet` came from `file` (else from the embedded copy)
	String file;              // owned: the file found by the last load ("" if none); watched for changes
	sz dir;                   // the index of `file`'s directory in `GalleryThemes.dirs`
	Time mtime;               // `file`'s modification time at the last load
	bool has_error;           // did the last load of `file` fail to parse
	StyleParseError error;    // that error (line, column, message)
	int reloads;              // how many times the sheet was (re)loaded
}

<* Where the error of the last load is: `line:column: message`, in tmem. *>
fn String GalleryTheme.error_text(&self)
	=> string::tformat("%s:%d:%d: %s", self.file, self.error.line, self.error.column, self.error.message());


<*
 The gallery's themes and the selected one. Allocated with `allocator`; `free` releases them (after uninstalling
 the selected one from the Context it was installed in).
*>
struct GalleryThemes
{
	Allocator allocator;
	List{ThemeDir} dirs;               // the directories searched for theme files, in order
	GalleryTheme[THEME_COUNT] themes;
	int selected;                      // 0: none (egui's own look), else 1 + the theme's index
	int installed;                     // what is installed in `ctx` (as `selected`)
	bool watch;                        // reload the selected theme when its file changes
	double next_poll;                  // input time of the next file check
	bool has_saved_visuals;            // was `saved_visuals` taken (when a theme replaced egui's look)
	Visuals saved_visuals;             // egui's visuals before the first theme, restored by "None"
	Context* ctx;                      // where `installed` is installed
}

<* Set up the themes, none selected, with no search directory yet. *>
fn void GalleryThemes.init(&self, Allocator allocator)
{
	*self = { .allocator = allocator, .watch = true };
	self.dirs.init(allocator);
}

<* Uninstall the installed theme (from the Context it was installed in) and free everything. *>
fn void GalleryThemes.free(&self)
{
	self.uninstall();
	foreach (&t : self.themes)
	{
		if (t.loaded) t.sheet.free();
		if (t.file.len) t.file.free(self.allocator);
		*t = {};
	}
	foreach (d : self.dirs)
	{
		d.path.free(self.allocator);
		d.label.free(self.allocator);
	}
	self.dirs.free();
}

<*
 Add a directory to look for the theme files in (after the ones added before), named `label` in the UI (e.g.
 "next to the exe"; the path if empty). Both are copied.
*>
fn void GalleryThemes.add_dir(&self, String dir, String label = "")
{
	self.dirs.push({ dir.copy(self.allocator), (label.len ? label : dir).copy(self.allocator) });
}

<* The path of theme `i`'s file in the first search directory that has it, and that directory's index. @return? NOT_FOUND *>
fn String? GalleryThemes.find_file(&self, int i, sz* dir_index = null, Allocator allocator = tmem)
{
	foreach (k, d : self.dirs)
	{
		String path = d.path.len ? string::format(allocator, "%s/%s", d.path, THEME_FILES[i]) : THEME_FILES[i].copy(allocator);
		if (file::is_file(path))
		{
			if (dir_index) *dir_index = k;
			return path;
		}
		path.free(allocator);
	}
	return NOT_FOUND~;
}

<* Put `sheet` in place of theme `i`'s sheet, re-installing it if it is installed (the Context borrows it). *>
fn void GalleryThemes.replace_sheet(&self, int i, StyleSheet sheet)
{
	GalleryTheme* t = &self.themes[i];
	bool is_installed = self.ctx && self.installed == i + 1;
	if (is_installed) self.ctx.set_style_sheet(null);
	if (t.loaded) t.sheet.free();
	t.sheet = sheet;
	t.loaded = true;
	t.reloads++;
	if (is_installed) self.ctx.use_theme(&t.sheet);
}

<*
 (Re)load theme `i` from its file, or from the embedded copy when no search directory has the file. Returns
 false if the file failed to parse: the previous sheet stays (the embedded copy if there was none) and the error
 is recorded in the theme.
*>
fn bool GalleryThemes.load(&self, int i)
{
	GalleryTheme* t = &self.themes[i];
	if (t.file.len) t.file.free(self.allocator);
	t.file = "";
	t.mtime = (Time)0;
	t.has_error = false;
	@pool()
	{
		if (try path = self.find_file(i, &t.dir))
		{
			t.file = path.copy(self.allocator);
			t.mtime = file::last_modified(path) ?? (Time)0;
			StyleParseError err;
			if (try sheet = style_sheet::load_file(self.allocator, path, &err))
			{
				self.replace_sheet(i, sheet);
				t.from_file = true;
				return true;
			}
			t.has_error = true;
			t.error = err;
			if (t.loaded) return false;   // keep the previous sheet
		}
	};
	// No file (or a broken one and nothing loaded yet): the copy embedded at compile time.
	if (try sheet = style_sheet::parse(self.allocator, THEME_EMBEDDED[i]))
	{
		self.replace_sheet(i, sheet);
		t.from_file = false;
	}
	return !t.has_error;
}

<* Uninstall the installed theme from its Context and give egui its own look back. *>
fn void GalleryThemes.uninstall(&self)
{
	if (!self.ctx || !self.installed) return;
	self.ctx.set_style_sheet(null);
	if (self.has_saved_visuals) self.ctx.set_visuals(self.saved_visuals);
	self.installed = 0;
}

<*
 Make `ctx` show the selected theme (call it once a frame, before the widgets): install or uninstall it as the
 picker says, and reload the selected theme when its file changed (if `watch`).
*>
fn void GalleryThemes.apply(&self, Context* ctx)
{
	if (self.ctx != ctx)
	{
		// A new Context (it does not have our sheet): start over.
		self.ctx = ctx;
		self.installed = 0;
	}
	if (self.selected != self.installed)
	{
		if (!self.selected)
		{
			self.uninstall();
		}
		else
		{
			int i = self.selected - 1;
			if (!self.themes[i].loaded) (void)self.load(i);
			if (!self.installed)
			{
				self.saved_visuals = ctx.global_style().visuals;
				self.has_saved_visuals = true;
			}
			if (self.themes[i].loaded) ctx.use_theme(&self.themes[i].sheet);
			self.installed = self.themes[i].loaded ? self.selected : 0;
		}
	}
	if (self.watch && self.selected) self.poll(ctx);
}

<* Reload the selected theme if its file changed since it was loaded (at most every `THEME_POLL_INTERVAL`). *>
fn void GalleryThemes.poll(&self, Context* ctx)
{
	double now = ctx.input().time;
	ctx.request_repaint_after((float)THEME_POLL_INTERVAL);
	if (now < self.next_poll) return;
	self.next_poll = now + THEME_POLL_INTERVAL;
	int i = self.selected - 1;
	GalleryTheme* t = &self.themes[i];
	if (!t.file.len)
	{
		// Embedded: pick the file up if it appears.
		@pool()
		{
			if (@ok(self.find_file(i))) (void)self.load(i);
		};
		return;
	}
	Time? m = file::last_modified(t.file);
	if (catch m) return;
	if (m != t.mtime) (void)self.load(i);
}

<* The theme picker: None / the themes, where the selected one came from, "Reload from file" (when there are theme folders) and its errors. *>
fn void GalleryThemes.ui(&self, Ui* ui)
{
	ui.label("Theme:");
	ui.horizontal_wrapped(fn (Ui* ui, void* user) {
		GalleryThemes* s = user;
		if (ui.selectable_label(s.selected == 0, "None").on_hover_text("egui's own look").clicked()) s.selected = 0;
		foreach (i, name : THEME_NAMES)
		{
			if (ui.selectable_label(s.selected == (int)i + 1, name).clicked()) s.selected = (int)i + 1;
		}
	}, self);
	if (!self.selected) return;
	GalleryTheme* t = &self.themes[self.selected - 1];
	ui.@with_class("theme-source"; Ui* src) {
		GalleryThemes* s = self;
		if (t.from_file)
		{
			// Short (the full path can be wider than the panel); the full path in the tooltip.
			src.add(&&label::new(src.ctx.format("from themes/%s", THEME_FILES[s.selected - 1])).truncate()).on_hover_text(t.file);
			src.add(&&label::new(src.ctx.format("(%s)", s.dirs[t.dir].label)).truncate()).on_hover_text(t.file);
		}
		else
		{
			src.add(&&label::new(t.loaded ? "from the embedded copy" : "(not loaded)").truncate())
				.on_hover_text("The copy embedded at compile time: no themes/ file was found");
		}
	};
	// Without theme folders (the web gallery) there are only the embedded copies: nothing to reload or watch.
	if (self.dirs.len()) ui.horizontal_wrapped(fn (Ui* ui, void* user) {
		GalleryThemes* s = user;
		if (ui.button("Reload from file").on_hover_text("Read the .css file again (edit it and see the changes)").clicked())
		{
			(void)s.load(s.selected - 1);
		}
		ui.checkbox(&s.watch, "Watch").on_hover_text("Reload when the file changes");
	}, self);
	if (t.has_error)
	{
		ui.@with_class("theme-error"; Ui* e) {
			e.add(&&label::new(e.ctx.format("Parse error (previous theme kept):\n%s", t.error_text())));
		};
	}
}
