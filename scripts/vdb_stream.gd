extends RefCounted
const LIMIT:=20*1024*1024
const FRAMES:=300
const AHEAD:=4
var cache:Dictionary={}
var worker:=Thread.new()
var lock:=Mutex.new()
var wake:=Semaphore.new()
var wanted:=-1
var quit:=false
var error:=""
var io_usec:Array[int]=[]

static func load_frame(i:int) -> PackedByteArray:
	var file:=FileAccess.open("res://data/raffo/%04d.zst"%i,FileAccess.READ)
	if file==null or file.get_length()<5 or file.get_length()>LIMIT: return PackedByteArray()
	var n:=file.get_32()
	if n<16 or n>LIMIT: return PackedByteArray()
	var src:=file.get_buffer(file.get_length()-4)
	var raw:=src.decompress(n,FileAccess.COMPRESSION_ZSTD)
	if raw.size()!=n or raw.decode_u32(8)!=352 or raw.decode_u32(12)!=1: return PackedByteArray()
	var blocks:=raw.decode_u32(0)
	var count:=raw.decode_u32(4)
	if blocks>88*88*88 or count>blocks*64 or n!=16+blocks*16+((count+1)/2)*4: return PackedByteArray()
	return raw

func start() -> void:
	worker.start(fill)

func stop() -> void:
	if not worker.is_started(): return
	lock.lock()
	quit=true
	lock.unlock()
	wake.post()
	worker.wait_to_finish()

func fill() -> void:
	while true:
		wake.wait()
		while true:
			lock.lock()
			if quit:
				lock.unlock()
				return
			var k:=-1
			for j in range(wanted,mini(FRAMES,wanted+AHEAD)):
				if not cache.has(j):
					k=j
					break
			lock.unlock()
			if k<0: break
			var raw:=load_frame(k)
			lock.lock()
			if raw.is_empty():
				error="无法读取 VDB 帧 %04d"%k
				lock.unlock()
				return
			if k>=wanted and k<wanted+AHEAD: cache[k]=raw
			lock.unlock()

func evict(k:int) -> void:
	for j in cache.keys():
		if j<k or j>=k+AHEAD: cache.erase(j)

func pair(k:int,blocking:bool) -> Array:
	if blocking:
		evict(k)
		for j in [k,k+1]:
			if not cache.has(j):
				var start_time:=Time.get_ticks_usec()
				var data:=load_frame(j)
				io_usec.append(Time.get_ticks_usec()-start_time)
				if data.is_empty():
					error="无法读取 VDB 帧 %04d"%j
					return []
				cache[j]=data
		return [cache[k],cache[k+1]]
	lock.lock()
	if wanted!=k:
		wanted=k
		evict(k)
		wake.post()
	var result:=[]
	if cache.has(k) and cache.has(k+1): result=[cache[k],cache[k+1]]
	lock.unlock()
	return result
