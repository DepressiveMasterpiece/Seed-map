class_name Chunk
extends RefCounted
# One 16 x 72 x 16 column of blocks (shared by the game client and the server app).

var data := PackedByteArray()      # CS * SY * CS block ids, index = (y * CS + z) * CS + x (chunk-local)
var top := 0                       # highest y that may hold a non-air block (speeds up meshing)
var dirty := false                 # edited by the player -> must be saved, never regenerated
var meshed := false                # mesh + collision are built (or the chunk is empty)
var node: MeshInstance3D = null
var farm := {}                     # Vector3i (local x, y, z) -> true for farmland and crop blocks (ticked for growth)
var mesh_ver := 0                  # bumped on every remesh request; stale worker results are dropped
var mesh_wait := false             # a mesh job for the latest version is still in flight
var water_seeds := PackedInt32Array()  # cave waterfalls: air cells (index) next to a generated spring, started when the chunk loads
