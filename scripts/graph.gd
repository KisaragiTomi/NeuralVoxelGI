extends RefCounted

const PATH := "res://data/"
static func load_meta() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(PATH+"scene.json"))

static func read_file(name: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(PATH+name+".bin")

static func header(m: Dictionary) -> String:
	return """#version 450
#define FACES %d
#define GRID ivec3(%d,%d,%d)
#define SOFT %d
#define RAYS %d
""" % [m.faces,m.size[0],m.size[1],m.size[2],m.soft_samples,m.rays]

static func src(file: String) -> String:
	return FileAccess.get_file_as_string("res://shaders/"+file)+"\n"

static func input(name: String) -> Dictionary:
	var data := read_file(name)
	return {"name":name, "bytes":data.size(), "data":data}

static func buf(name: String, size_bytes: int) -> Dictionary:
	return {"name":name, "bytes":size_bytes}

static func dispatch(kernel: String, reads: Array, writes: Array, faces: int, lights: int) -> Dictionary:
	var bindings := []
	for id in reads:
		bindings.append({"buffer":id,"mode":"r"})
	for id in writes:
		bindings.append({"buffer":id,"mode":"w"})
	return {"kernel":kernel, "groups":Vector3i(ceili(faces/64.0),lights,1), "bindings":bindings}
