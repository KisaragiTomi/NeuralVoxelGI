"""Assemble the standalone demo gallery. Only explicit project captures are embedded."""
import base64
import json
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / 'docs'
ASSETS = set()

def group(title, entries, prefix=''):
    items = []
    for name, desc in entries.items():
        path = prefix + name
        if not path.endswith('.mp4'):
            path += '.png'
        if not (DOCS/path).is_file():
            raise FileNotFoundError(path)
        if path.split('/')[0] not in {'sky','transfer','raynet','blast','stability'} and '/' in path:
            raise ValueError(path)
        ASSETS.add(path)
        items.append([path,desc])
    return [title,items]

views = dict(close='特写',wide='全景',low='低角度',top='俯视',side='侧面')
levels = dict(march24='24 步',ref128='128 步参考',off='关闭云层')
shared = []
for shape, name in dict(ring='环形云',bands='条带云',original='庭院云').items():
    for view, label in views.items():
        if view=='side' and shape!='original':
            continue
        choices=dict(tap8='共享网络 × 8',mix8='分层合成 × 8',tap4='共享网络 × 4',mix4='分层合成 × 4',**levels)
        if shape=='original':
            choices['fine']='专用网络'
        shared.append(group(name+' · '+label,choices,'transfer/'+shape+'_'+view+'_'))

demos = [
    dict(name='日光庭院',code='LIGHT',title='体素光照与倒影',note='切换参考光照、神经重建和误差图。水面反射会沿视线查询体素场。',fact='23,487 个表面体素  /  直射与间接光各 16 维',groups=[
        group('庭院光照',{'1':'神经重建','2':'参考光照','3':'误差热图','4':'仅直射','indirect':'仅间接光','manual':'自由换光','next':'另一太阳方向'}),
        group('直射遮挡',dict(neural='神经遮挡',traced='实时追踪')),
        group('池面特写',dict(pool_close='开启反射',pool_flat='关闭反射')),
        group('水面与视角',dict(reflection='开启反射',matte='关闭反射',other_view='另一视角'))]),
    dict(name='云层预览',code='VOLUME',title='半透明体积云',note='比较不同积分步数下的细小云丝。切到特写更容易看到差异。',fact='256 × 48 × 192  /  R8 密度场',groups=[
        group(name,{'24':'24 步','128':'128 步参考','0':'关闭云层','12':'12 步','48':'48 步'},'1920x1080_'+key)
        for key,name in [('near_','云层特写'),('','庭院全景')]]+[group('运行界面',dict(clouds='24 步'))]),
    dict(name='神经云对照',code='RAY NET',title='一次推理还原整条光线',note='每条射线预测预乘颜色和透射率。低角度下，留意薄云轮廓和内部明暗。',fact='5 个机位  /  轻量与精细两档',groups=[
        group(label,dict(fine='精细网络',compact='轻量网络',**levels),'raynet/'+v+'_') for v,label in views.items()
    ]+[group('运行界面',dict(preview='精细',compact_preview='轻量特写'),'raynet/')]),
    dict(name='跨云形对照',code='TRANSFER',title='同一套权重，三种云形',note='在相同特征图上对比网络和分层合成。数字表示每条射线读取纹理的次数。',fact='13 个机位  /  4 或 8 次读取',groups=shared+[group('运行界面',dict(preview='全景',detail='特写'),'transfer/')]),
    dict(name='云海飞行',code='FLIGHT',title='穿越云海，观察远景',note='远景对照录像上半幅为旧版，下半幅为改进版。静帧可比较不同积分方法。',fact='实时演算录制  /  5 个静态机位',groups=[
        group('飞行录像',{'sky/flight.mp4':'新版巡航','stability/compare.mp4':'远景对照','stability/original.mp4':'旧版巡航'})]+[
        group(label,dict(low48='低分辨率 48 步',march24='24 步',ref128='128 步参考',net4='共享网络 × 4',net8='共享网络 × 8',mix4='分层合成 × 4',mix8='分层合成 × 8',off='晴空'),'sky/'+v+'_')
        for v,label in dict(dawn='晨光',drift='低空',above='俯瞰',sunset='落日',blue='晴海').items()
    ]+[group('运行界面',dict(preview='巡航'),'sky/')]),
    dict(name='核爆云渲染',code='PLUME',title='程序化蘑菇云',note='完整录像开头有亮闪，闪动对照左侧为旧版。可先观看避开强光的环绕镜头。',fact='程序化体积  /  224 × 192 × 224',groups=[
        group('动画录像',{'orbit.mp4':'环绕镜头','blast.mp4':'完整录像 · 含亮闪','stability.mp4':'闪动对照'},'blast/')]+[
        group(label,dict(balanced='均衡',fine='精细',fast='快速',ref='参考'),'blast/'+v+'_')
        for v,label in dict(crown='烟柱成形',roll='云冠翻卷',fire='火球上升',ash='余烬',quiet='静场',flash='起爆').items()
    ]+[group('运行界面',dict(preview='控制面板',orbit='侧上方'),'blast/')]),
    dict(name='核爆 VDB',code='SOURCE',title='核爆 VDB 素材来源',note='Raffo VFX 提供的三维动画序列。这里只列出原作者和下载地址。',fact='外部资源  /  需要联网',groups=[]),
]

def encode(key):
    movie=key.endswith('.mp4')
    path=DOCS/key
    if movie:
        dest=cache/(key.replace('/','_')+'.mp4')
        args=['-vf','scale=1120:-2','-c:v','libx264','-preset','fast','-crf','21','-pix_fmt','yuv420p','-movflags','+faststart']
        mime='video/mp4'
    else:
        dest=cache/(key.replace('/','_')+'.webp')
        args=['-vf',"scale='min(1440,iw)':-2:flags=lanczos",'-frames:v','1','-c:v','libwebp','-quality','91','-compression_level','3']
        mime='image/webp'
    if not dest.exists() or dest.stat().st_mtime<path.stat().st_mtime:
        subprocess.run(['ffmpeg','-v','error','-nostdin','-y','-threads','2','-i',str(path),'-an',*args,'-threads','2',str(dest)],check=True)
    return 'data:'+mime+';base64,'+base64.b64encode(dest.read_bytes()).decode('ascii')

if __name__=='__main__':
    import sys
    with tempfile.TemporaryDirectory() as temp:
        cache=Path(sys.argv[1]) if len(sys.argv)>1 else Path(temp)
        cache.mkdir(parents=True,exist_ok=True)
        keys=sorted(ASSETS)
        with ThreadPoolExecutor(3) as pool:
            media=dict(zip(keys,pool.map(encode,keys)))
        print(len(keys),'captures',sum(map(len,media.values())),'bytes',flush=True)
        data=json.dumps(dict(demos=demos,media=media),ensure_ascii=False,separators=(',',':'))
        template=Path(__file__).with_name('demos.template.html').read_text(encoding='utf-8')
        assert template.count('__DEMO_DATA__')==1
        (ROOT/'Demos.html').write_text(template.replace('__DEMO_DATA__',data),encoding='utf-8',newline='\n')
