extends SceneTree
# Runtime data only. The local VDB cache, benchmarks, and training outputs
# are intentionally outside the package.
const Menu = preload("res://scripts/demos.gd")
const DATA := [
	"scene.json", "stats.json", "direct_stats.json", "ray_compact.json",
	"ray_fine.json", "transfer4.json", "transfer8.json", "weights.bin",
	"direct_weights.bin", "features.bin", "direct_features.bin", "faces.bin",
	"solid.bin", "suns.bin", "reference.bin", "direct_reference.bin",
	"clouds.bin", "clouds_bands.bin", "clouds_ring.bin", "sky_noise.bin",
	"sky_weather.bin", "blast_mips.bin", "ray_compact_atlas.bin", "ray_compact_net.bin",
	"ray_fine_atlas.bin", "ray_fine_net.bin", "transfer4_net.bin", "transfer8_net.bin"
]

func _initialize() -> void:
	var files := PackedStringArray(["project.godot", "demos.tscn", "main.tscn", "sky.tscn", "blast.tscn"])
	for folder in ["scripts", "shaders"]:
		for file in DirAccess.get_files_at("res://" + folder):
			if not file.begins_with("vdb_") and file.get_extension() in ["gd", "gdshader", "inc", "comp"]:
				files.append(folder + "/" + file)
	for file in DATA: files.append("data/" + file)
	for cover in Menu.COVERS: files.append("docs/" + cover + ".png")
	var pack := PCKPacker.new()
	var result := pack.pck_start(ProjectSettings.globalize_path("res://NeuralVoxelGI.pck"))
	for file in files:
		if result != OK: break
		result = pack.add_file("res://" + file, ProjectSettings.globalize_path("res://" + file))
		if result != OK: push_error("Could not add " + file)
	if result == OK: result = pack.flush()
	if result == OK: print("NeuralVoxelGI.pck ready: ", files.size(), " files")
	quit(result)
