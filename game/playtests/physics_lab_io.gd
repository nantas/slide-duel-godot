class_name PhysicsLabIO
extends RefCounted

const DRAFT_LOCAL_KEY := "slide_duel_tuning_draft_v1"
const DRAFT_PATH := "res://reports/physics_tuning/draft.json"
const BASELINE_PATH := "res://reports/physics_tuning/review_baseline.json"
const SUMMARY_PATH := "res://reports/physics_tuning/review_summary.json"
const BRIDGE := """
window.__sdTuning ??= {
  read() {
    try { return JSON.parse(localStorage.getItem(key)); }
    catch { return null; }
  },
  store(value) {
    try {
      if (value === null) localStorage.removeItem(key);
      else localStorage.setItem(key, JSON.stringify(value));
      return true;
    } catch { return false; }
  },
  async get(route) {
    try {
      const response = await fetch('/api/tuning-' + route, {
        cache: 'no-store', signal: AbortSignal.timeout(5000)
      });
      return response.ok ? await response.json() : {};
    } catch { return {}; }
  },
  async load(id) {
    this.loadId = id;
    this.loaded = null;
    await this.pending;
    const [live, draft, review] = await Promise.all([
      this.get('catalog'), this.get('draft'), this.get('baseline')
    ]);
    if (this.loadId !== id) return;
    const local = this.read();
    const remote = draft.draft;
    const saved = local && (!remote || Date.parse(local.saved_at) >= Date.parse(remote.saved_at))
      ? local : (remote || local);
    this.loaded = {catalog: live.catalog, draft: saved, baseline: review.baseline,
      summary: review.summary};
  },
  mutate(value, id) {
    const stored = this.store(value);
    this.mutation = null;
    this.mutationId = id;
    const done = async () => {
      let persisted = false;
      try {
        const response = await fetch('/api/tuning-draft', {
          method: value === null ? 'DELETE' : 'POST',
          headers: {'Content-Type': 'application/json'},
          body: value === null ? undefined : JSON.stringify(value),
          signal: AbortSignal.timeout(5000)
        });
        persisted = response.ok;
      } catch {}
      if (id === this.mutationId) this.mutation = {persisted, stored, clear: value === null};
    };
    this.pending = (this.pending || Promise.resolve()).then(done);
  },
  take(slot, id) {
    if ((slot === 'loaded' ? this.loadId : this.mutationId) !== id) return '';
    const value = this[slot];
    this[slot] = null;
    return value ? JSON.stringify(value) : '';
  }
};
"""

var _load_id := ""
var _mutation_id := ""


static func payload(catalog: Dictionary, diff: Dictionary, note: String) -> Dictionary:
	return {
		"saved_at": Time.get_datetime_string_from_system(true) + "Z",
		"source": "physics_lab",
		"note": note,
		"catalog": catalog,
		"diff": diff,
	}


static func load_browser_draft() -> Dictionary:
	if OS.has_feature("web"):
		return draft_catalog(_parse(_browser("return JSON.stringify(window.__sdTuning.read());")))
	return draft_catalog(_read_path(DRAFT_PATH))


static func clear_browser_draft() -> void:
	if OS.has_feature("web"):
		_browser("window.__sdTuning.mutate(null, 'navigation');")
	else:
		_remove_local_file()


static func draft_catalog(record: Dictionary) -> Dictionary:
	var catalog: Variant = record.get("catalog")
	if catalog is Dictionary and DuelPhysicsCatalog.validate_snapshot(catalog).is_empty():
		return catalog as Dictionary
	return { }


static func _browser(code: String) -> Variant:
	return JavaScriptBridge.eval(
		"(() => { const key = %s; %s\n%s\n})()" % [JSON.stringify(DRAFT_LOCAL_KEY), BRIDGE, code],
		true,
	)


static func _take(slot: String, id: String) -> Dictionary:
	return _parse(_browser("return window.__sdTuning.take('%s', %s);" % [slot, JSON.stringify(id)]))


static func _parse(value: Variant) -> Dictionary:
	if not value is String or (value as String).is_empty():
		return { }
	var data: Variant = JSON.parse_string(value)
	return data as Dictionary if data is Dictionary else { }


static func _read_path(path: String) -> Dictionary:
	return DuelPhysicsCatalog.load_snapshot_from_file(ProjectSettings.globalize_path(path))


static func _write_path(path: String, text: String) -> Error:
	var absolute := ProjectSettings.globalize_path(path)
	var err := DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	if err != OK:
		return err
	var temporary := absolute + ".%d.tmp" % OS.get_process_id()
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(text)
	file.flush()
	err = file.get_error()
	file.close()
	if err == OK:
		err = DirAccess.rename_absolute(temporary, absolute)
	if err != OK:
		DirAccess.remove_absolute(temporary)
	return err


static func _remove_local_file() -> Error:
	var path := ProjectSettings.globalize_path(DRAFT_PATH)
	return DirAccess.remove_absolute(path) if FileAccess.file_exists(path) else OK


func begin_load() -> void:
	if OS.has_feature("web"):
		_load_id = str(get_instance_id())
		_browser("window.__sdTuning.load(%s)" % JSON.stringify(_load_id))


func poll_load() -> Dictionary:
	if OS.has_feature("web"):
		return _take("loaded", _load_id)
	return {
		"catalog": load_live_catalog(),
		"draft": _read_path(DRAFT_PATH),
		"baseline": _read_path(BASELINE_PATH),
		"summary": _read_path(SUMMARY_PATH),
	}


func remember_loaded_draft(record: Dictionary) -> void:
	if OS.has_feature("web"):
		var json := JSON.stringify(record)
		_browser("window.__sdTuning.store(JSON.parse(%s));" % JSON.stringify(json))


func load_live_catalog() -> Dictionary:
	if not OS.has_feature("web"):
		DuelPhysicsCatalog.reload_from_disk()
	return DuelPhysicsCatalog.saved_snapshot()


func save_draft(catalog: Dictionary, diff: Dictionary, note: String) -> String:
	var record := payload(catalog, diff, note)
	if OS.has_feature("web"):
		_mutation_id = str(get_instance_id()) + ":" + str(Time.get_ticks_usec())
		var json := JSON.stringify(record)
		_browser(
			"window.__sdTuning.mutate(JSON.parse(%s), %s)"
			% [JSON.stringify(json), JSON.stringify(_mutation_id)]
		)
		return "正在保存草稿…"
	if _write_path(DRAFT_PATH, JSON.stringify(record, "\t")) == OK:
		return "已持久化保存草稿"
	return "写入草稿失败，请检查目录权限"


func clear_draft() -> String:
	if OS.has_feature("web"):
		_mutation_id = str(get_instance_id()) + ":" + str(Time.get_ticks_usec())
		_browser("window.__sdTuning.mutate(null, %s)" % JSON.stringify(_mutation_id))
		return "正在清除草稿…"
	return "已清除草稿" if _remove_local_file() == OK else "清除草稿失败，请检查目录权限"


func poll_status() -> String:
	if not OS.has_feature("web") or _mutation_id.is_empty():
		return ""
	var result := _take("mutation", _mutation_id)
	if result.is_empty():
		return ""
	_mutation_id = ""
	if result.clear:
		if result.persisted and result.stored:
			return "已清除草稿"
		return "已清除浏览器草稿（仅本机可清除文件）" if result.stored else "清除草稿失败"
	if result.persisted:
		return "已持久化保存草稿"
	return "已存浏览器草稿（仅本机可写盘）" if result.stored else "保存草稿失败"


func export_patch(payload_json: String, filename: String) -> String:
	if OS.has_feature("web"):
		_browser(
			"""
const json = %s;
const name = %s;
navigator.clipboard?.writeText(json).catch(() => {});
const href = URL.createObjectURL(new Blob([json], {type: 'application/json'}));
const link = document.createElement('a');
link.href = href;
link.download = name;
link.click();
setTimeout(() => URL.revokeObjectURL(href), 1000);
"""
			% [JSON.stringify(payload_json), JSON.stringify(filename)]
		)
		return "已下载调参补丁"
	DisplayServer.clipboard_set(payload_json)
	if _write_path(DRAFT_PATH.get_base_dir().path_join(filename.get_file()), payload_json) == OK:
		return "补丁已写入文件并复制到剪贴板"
	return "已复制补丁，文件写入失败"
