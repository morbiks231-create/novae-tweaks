pragma ComponentBehavior: Bound
import QtQuick
import "../../utils/widgetgrid.js" as WidgetGrid
import QtQuick.Layouts
import QtQuick.Controls as QQC
import Quickshell.Io
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services
import qs.utils

Item {
    id: root
    required property var host
    required property string path
    property string backend: ""
    property string startedPath
    property string view: ""
    property string draft: ""
    property string status: "Читаю обои…"
    property bool helpOpen:false
    property bool fxMode:false
    property int fxGroup:0
    property bool cut:false
    property bool clean:true
    property int tolerance:25
    property var markRedo:[]
    readonly property bool canUndo:trackVisible?!busy&&keyUndo.length>0:!busy&&!historyMode&&!live&&(detailMode?marks.length:undo.length)>0
    readonly property bool canRedo:trackVisible?!busy&&keyRedo.length>0:!busy&&!historyMode&&!live&&(detailMode?markRedo.length:redo.length)>0

    readonly property bool colorTool:tool==="smart"||tool==="wand"
    property bool modelAvailable:false
    readonly property var toolbox:[
        ["smart","brush","Умная кисть"],["wand","magic_button","Волшебная палочка"],
        ["lasso","lasso_select","Умное лассо"],["box","select_all","Рамка"],["add","add_circle","Выделить объект"],["sub","do_not_disturb_on","Отметить фон"],
        ["paint","edit","Карандаш"],["erase","ink_eraser","Ластик"],["pan","pan_tool","Рука"]
    ].filter(t=>modelAvailable||!["box","add","sub"].includes(t[0]))
    function chooseTool(id){
        tool=id
        if((colorTool||tool==="lasso") && !dirty && (existing||draft) && !detailMode){
            detailMode=true
            removeDetail=false
        }
    }
    function adjustTolerance(n){
        tolerance=Math.round(n)
        const list=detailMode?marks:actions
        const last=list[list.length-1]
        if(last?.tool!==tool||last.i!==frame||(!detailMode&&!dirty))return
        const next=list.slice(0,-1).concat([Object.assign({},last,{tolerance:tolerance})])
        if(detailMode)mark(next)
        else change(next)
    }
    function showCut(value){
        cut=value;showMask=true;send("show")
    }
    function openTab(index){
        finishField();picking=false;confirmRemove=false
        if(index===0)layerIndex=-1
        if(index===1){
            if(layerIndex<0&&!subject){
                if(!layers.length){openTab(0);return}
                selectLayer(stackOrder.find(i=>i>=0))
            }
            if(!fxMode)fxPanel=0
        }
        if(index===4){enterHistory();return}
        if(!trackOpen)playhead=frame
        if(advanced&&hasTracks)trackOpen=true
        mediaMode=index===3
        fxMode=index===1
        live=index!==0
        playInterval=false
        toolsScroll.contentY=0
    }
    property string tool: "smart"
    property int frame: 0
    property int total: 1
    property int progress: 0
    property bool detailMode:false
    property bool removeDetail:false
    property int reach:-1
    property var marks:[]
    property var missed:[]
    property bool mediaMode:false
    property bool playInterval:false
    property int layerIndex:-1
    property int fxPanel:0
    property var stamps:[]
    property bool advanced:false
    function switchMode(detailed){
        finishField()
        running=false;playInterval=false;picking=false
        if(detailed)playhead=hasTracks?Math.max(0,mediaHost?.frame??frame):frame
        if(status.startsWith("Параметр анимирован"))status=""
        advanced=detailed
        trackOpen=detailed
        if(!detailed)curveOpen=false
        toolsScroll.contentY=0
    }
    property bool trackOpen:false
    property int playhead:0
    property bool running:false
    property var easeMode:0
    property int magnification:1
    property var keyUndo:[]
    property var keyRedo:[]
    property var copiedPose:null
    property int lastEdited:-1
    property double lastWrite:0
    readonly property bool trackVisible:advanced&&trackOpen&&live&&(mediaMode||fxMode)&&!historyMode&&!changedPath
    readonly property int countFrames:total>1?total:150
    readonly property var track:layerIndex<0?(options.fx??{}):(layers[layerIndex]??{})
    property string channel:"all"
    property bool curveOpen:false
    property string lastChannel:""
    readonly property real bandHeight:Math.max(206,Math.min(326,Math.round(host.height*.30)))
    readonly property var lanes:DepthMotion.split(track,layerIndex<0)
    readonly property var channelIds:layerIndex<0?["fx"]:DepthMotion.basic
    readonly property var keys:channel==="all"?DepthMotion.summary(lanes):(lanes[channel]?.keys??[])
    readonly property var exact:keys.find(k=>k.at===playhead)
    readonly property var segment:keys.length?DepthMotion.interval({keys:keys,cycle:cycling},playhead,countFrames).a:null
    readonly property var nextSegment:keys.length?DepthMotion.interval({keys:keys,cycle:cycling},playhead,countFrames).b:null
    readonly property var pose:layerIndex<0?{fx:DepthMotion.effect(track,playhead,countFrames)}:DepthMotion.value(track,playhead,countFrames)
    readonly property var baseFx:DepthMotion.effects(layerIndex<0?track:track.fx,lanes,playhead,countFrames,false)
    readonly property bool cycling:channel==="all"?Object.values(lanes).every(l=>l.cycle!==false):lanes[channel]?.cycle!==false
    readonly property bool hasTracks:Object.keys(lanes).length>0
    readonly property bool motionLocked:!advanced&&!!(lanes.position||lanes.size||lanes.angle||lanes.opacity)
    readonly property var easing:segment?.ease??easeMode
    function selectChannel(index,id){
        if(index!==layerIndex)selectLayer(index)
        channel=id
        if(id==="all")curveOpen=false
        if(id.startsWith("fx.")){fxMode=true;mediaMode=false;fxPanel=id==="fx.color"?2:1
            const k=id.slice(3)
            fxGroup=["shadow","blur","dx","dy"].includes(k)?1:["light","contrast","saturation","warmth","mix","hue"].includes(k)?2:["speed","amount"].includes(k)?3:0
        }else if(id==="fx"){fxMode=true;mediaMode=false}
        else if(id!=="all"){mediaMode=true;fxMode=false}
    }
    readonly property int playMs:total>1?Math.round((stamps[playhead]??0)/1000):Math.round(playhead*1000/30)
    onTrackVisibleChanged:if(!trackVisible)running=false
    function clearTrackHistory(){keyUndo=[];keyRedo=[];lastEdited=-1;copiedPose=null}
    onLayerIndexChanged:{channel="all";clearTrackHistory()}
    Shortcut{sequence:"Left";enabled:root.trackVisible&&!root.focusField&&!root.busy;onActivated:root.scrub(root.playhead-1)}
    Shortcut{sequence:"Right";enabled:root.trackVisible&&!root.focusField&&!root.busy;onActivated:root.scrub(root.playhead+1)}
    Shortcut{sequence:"Space";enabled:root.trackVisible&&!root.focusField&&!root.busy;onActivated:root.running=!root.running}

    function scrub(to){
        finishField()
        running=false
        playhead=Math.max(0,Math.min(countFrames-1,Math.round(to)))
    }
    function syncTime(ms){
        if(!running||!trackVisible)return
        let l=0,h=stamps.length
        while(l<h){
            const m=(l+h)>>1
            if(stamps[m]<=ms*1000+500)l=m+1
            else h=m
        }
        playhead=Math.max(0,l-1)
    }
    property double epoch:0
    onRunningChanged:if(running)epoch=Date.now()-playMs
    Timer{
        interval:16;running:root.trackVisible&&root.running&&root.total===1;repeat:true
        onTriggered:root.playhead=Math.floor((Date.now()-root.epoch)*.03)%root.countFrames
    }
    function jumpKey(direction){
        if(!keys.length)return
        const next=direction>0?keys.find(k=>k.at>playhead)??keys[0]:keys.slice().reverse().find(k=>k.at<playhead)??keys[keys.length-1]
        scrub(next.at)
    }
    function snapshotTrack(){return {at:playhead,lanes:lanes,id:channel}}
    function applyLanes(map){
        const merge=Object.assign({},track)
        delete merge.keys;delete merge.cycle
        if(Object.keys(map).length)merge.lanes=map
        else delete merge.lanes
        if(layerIndex<0)option("fx",merge)
        else{
            const next=layers.slice()
            next[layerIndex]=merge
            option("media",next)
        }
    }
    function commit(map,group=""){
        running=false
        const now=Date.now()
        if(!group||lastChannel!==group||lastEdited!==playhead||now-lastWrite>500)
            keyUndo=keyUndo.slice(-59).concat([snapshotTrack()])
        keyRedo=[];lastEdited=playhead;lastChannel=group;lastWrite=now
        applyLanes(map)
    }
    function restoreTrack(redoing){
        const stack=redoing?keyRedo:keyUndo
        if(!stack.length)return
        const saved=stack[stack.length-1]
        if(redoing){keyUndo=keyUndo.concat([snapshotTrack()]);keyRedo=stack.slice(0,-1)}
        else{keyRedo=keyRedo.concat([snapshotTrack()]);keyUndo=stack.slice(0,-1)}
        lastEdited=-1
        scrub(saved.at)
        channel=saved.id
        applyLanes(saved.lanes)
    }
    function affectedLanes(){
        return channel==="all"?Object.keys(lanes):[channel]
    }
    function insert(map,id,v){
        const lane=map[id]??{keys:[],cycle:true}
        const start=lane.keys.length?DepthMotion.interval(lane,playhead,countFrames).a:null
        const next=lane.keys.filter(k=>k.at!==playhead)
        next.push({at:playhead,ease:start?.ease??easeMode,v:v})
        map[id]={cycle:lane.cycle,keys:next.sort((a,b)=>a.at-b.at)}
    }
    function putKey(values={}){
        trackOpen=true;running=false
        const state=Object.assign({},pose,{fx:baseFx},values)
        const map=Object.assign({},lanes)
        const ids=channel==="all"?[...new Set(channelIds.concat(Object.keys(lanes)))]:[channel]
        for(const id of ids)insert(map,id,DepthMotion.read(id.startsWith("fx.")?pose:state,id))
        commit(map)
    }
    function toggleKey(){
        if(!exact){putKey();return}
        const map=Object.assign({},lanes)
        for(const id of affectedLanes()){
            const lane=map[id],next=lane.keys.filter(k=>k.at!==playhead)
            if(next.length)map[id]=Object.assign({},lane,{keys:next})
            else delete map[id]
        }
        commit(map)
    }
    function copyKey(){
        const values={}
        for(const id of channel==="all"?[...new Set(channelIds.concat(affectedLanes()))]:affectedLanes())
            values[id]=DepthMotion.read(id==="fx"?{fx:baseFx}:pose,id)
        copiedPose={id:channel,values}
    }
    function pasteKey(){
        if(copiedPose?.id!==channel)return
        const map=Object.assign({},lanes)
        for(const id in copiedPose.values)insert(map,id,copiedPose.values[id])
        commit(map)
    }
    function moveKey(at,to){
        if(at===to||keys.some(k=>k.at===to)){scrub(at);return}
        scrub(at)
        const map=Object.assign({},lanes)
        for(const id of affectedLanes()){
            const lane=map[id]
            if(!lane)continue
            const list=lane.keys.map(k=>k.at===at?Object.assign({},k,{at:to}):k)
            map[id]=Object.assign({},lane,{keys:list.sort((a,b)=>a.at-b.at)})
        }
        commit(map)
        scrub(to)
    }
    function setEase(mode,drag=false){
        if(!segment){easeMode=mode;return}
        const map=Object.assign({},lanes)
        for(const id of affectedLanes()){
            const lane=map[id]
            if(!lane)continue
            const a=DepthMotion.interval(lane,playhead,countFrames).a
            map[id]=Object.assign({},lane,{keys:lane.keys.map(k=>k.at===a.at?Object.assign({},k,{ease:mode}):k)})
        }
        commit(map,drag?"curve:"+channel:"")
    }
    function toggleCycle(){
        const map=Object.assign({},lanes)
        for(const id of affectedLanes())if(map[id])map[id]=Object.assign({},map[id],{cycle:!cycling})
        commit(map)
    }
    function toggleTrack(){
        finishField()
        if(!trackOpen)playhead=hasTracks?(mediaHost?.frame??frame):frame
        trackOpen=!trackOpen
    }
    property bool timing:false
    property bool picking:false
    property Item pickWall:null
    property var focusField:null
    property var mediaHost:null
    property bool confirmRemove:false
    property int dropIndex:-1
    readonly property bool editingMedia:mediaMode||(fxMode&&layerIndex>=0)
    readonly property var layers:options.media??[]
    readonly property var mediaItem:layerIndex<0?null:pose
    readonly property var fx:pose?.fx??({})
    readonly property bool accent:fx.colorMode==="accent"||(!fx.colorMode&&!fx.color)
    readonly property color ink:accent?Colours.palette.primary:(fx.color??"#ff9970")
    readonly property var stackOrder:{
        const indices=layers.map((l,i)=>i).reverse()
        return indices.filter(i=>!layers[i].behind).concat([-1],indices.filter(i=>layers[i].behind))
    }
    DepthMixer{id:mixer}
    signal samplePoint(real u,real v)
    function finishField(){if(focusField)focusField.focus=false}
    function cancelField(){
        if(focusField){focusField.text=focusField.savedText;focusField.focus=false}
    }
    function acceptSample(hex){
        picking=false
        if(hex){setFx("color",hex);status=""}
        else status="Не удалось прочитать цвет обоев"
    }
    function reveal(){
        if(!options.enabled)option("enabled",true)
        if(mediaItem?.hidden)patchLayer("hidden",false)
    }
    // A simple style edit applies to the whole layer, including existing poses.
    // Keep individual parameter lanes, timestamps, easing and motion intact.
    function editAllStyles(edit){
        const lane=lanes.fx
        if(!lane){writeFx(edit(baseFx));return}
        const map=Object.assign({},lanes)
        map.fx=Object.assign({},lane,{keys:lane.keys.map(k=>Object.assign({},k,{v:edit(k.v)}))})
        clearTrackHistory()
        applyLanes(map)
    }
    function writeFx(value){
        if(value.enabled)reveal()
        if(lanes.fx){
            trackOpen=true
            const map=Object.assign({},lanes)
            insert(map,"fx",value)
            commit(map,"fx")
        }else if(layerIndex<0)option("fx",Object.assign({},value,track.lanes?{lanes:track.lanes}:{}))
        else patchLayer("fx",value)
    }
    function openAnimatedFx(id){
        switchMode(true)
        selectChannel(layerIndex,id)
    }
    function resetStyleParams(){
        const reset=f=>mixer.combine(mixer.chosen(f),{})
        if(advanced)writeFx(reset(baseFx))
        else editAllStyles(reset)
    }
    function setFx(key,value){
        if(!advanced&&lanes[key==="colorMode"?"fx.color":"fx."+key])return
        if(key!=="enabled"||value)reveal()
        if(!advanced){
            // Apply one consistent toggle to every pose, even for mixed states.
            const bit=(key==="look"||key==="motion")&&value?1<<(value-1):0
            const enable=bit && !(mixer.bits(baseFx,key)&bit)
            editAllStyles(f=>{
                if(bit&&!!(mixer.bits(f,key)&bit)===enable)return Object.assign({},f,{enabled:true})
                return mixer.edit(f,key,value)
            })
            return
        }
        const id="fx."+key
        if(lanes[id]){
            if(baseFx.enabled===false)writeFx(mixer.edit(baseFx,"enabled",true))
            trackOpen=true
            const map=Object.assign({},lanes)
            insert(map,id,value)
            commit(map,id)
            return
        }
        if(key==="colorMode"&&lanes["fx.color"]){
            setFx("color","accent")
            return
        }
        writeFx(mixer.edit(DepthMotion.editable(baseFx),key,value))
    }
    function togglePreset(name){
        const enable=!fx.enabled||!options.enabled||!!mediaItem?.hidden||!mixer.chosen(baseFx).includes(name)
        reveal()
        function change(f){
            const next=mixer.chosen(f).includes(name)===enable
                ? Object.assign({},f,{enabled:true}) : mixer.toggle(f,name)
            if(!advanced&&!enable&&!mixer.chosen(next).length)next.enabled=false
            return next
        }
        if(advanced)writeFx(change(baseFx))
        else editAllStyles(change)
    }
    function layerName(i){
        if(i<0)return "Персонаж"
        const item=layers[i]
        if(item?.name)return item.name
        const base=(item?.url??"").split("/").pop()
        try{return decodeURIComponent(base)}catch(e){return base}
    }
    function selectLayer(i){
        finishField()
        picking=false;playInterval=false;confirmRemove=false
        layerIndex=i
        if(advanced&&hasTracks&&!trackOpen){playhead=mediaHost?.frame??frame;trackOpen=true}
    }
    function changeLayer(i,values){
        if(i<0||!layers[i])return
        if(i===layerIndex&&hasTracks&&Object.keys(values).some(k=>k in DepthMotion.transform)){
            const map=Object.assign({},lanes)
            const changes=Object.assign({},values)
            const state=Object.assign({},pose,values)
            const ids=[...new Set(Object.keys(values).map(k=>k==="cx"||k==="cy"?"position":k))]
            let animated=false
            for(const id of ids){
                if(!map[id])continue
                if(!advanced){
                    status="Параметр анимирован. Откройте расширенный режим."
                    return
                }
                insert(map,id,DepthMotion.read(state,id))
                animated=true
                if(id==="position"){delete changes.cx;delete changes.cy}
                else delete changes[id]
            }
            if(animated){trackOpen=true;commit(map,ids.join("+"))}
            if(!Object.keys(changes).length)return
            values=changes
        }
        const next=layers.slice()
        next[i]=Object.assign({},next[i],values)
        option("media",next)
    }
    function patchLayer(field,value){
        const patch={}
        patch[field]=value
        changeLayer(layerIndex,patch)
    }
    function moveLayer(step){
        const order=stackOrder.slice()
        const pos=order.indexOf(layerIndex)
        if(pos+step<0||pos+step>=order.length)return
        order.splice(pos,1);order.splice(pos+step,0,layerIndex)
        const split=order.indexOf(-1)
        const old=layers
        const ids=order.filter(i=>i!==-1).reverse()
        const selected=ids.indexOf(layerIndex)
        const list=ids.map(i=>Object.assign({},old[i],{behind:order.indexOf(i)>split}))
        option("media",list)
        selectLayer(selected)
    }
    function cloneLayer(){
        if(!mediaItem)return
        const next=layers.slice()
        function shift(state){return Object.assign({},state,{cx:Math.min(1,state.cx+.035),cy:Math.min(1,state.cy+.035)})}
        const copy=shift(track)
        if(copy.lanes?.position){
            const pos=copy.lanes.position
            copy.lanes=Object.assign({},copy.lanes,{position:Object.assign({},pos,{keys:pos.keys.map(k=>Object.assign({},k,{v:k.v.map(n=>Math.min(1,n+.035))}))})})
        }
        if(copy.keys)copy.keys=copy.keys.map(k=>Object.assign({},k,{pose:shift(k.pose)}))
        next.splice(layerIndex+1,0,Object.assign(copy,{name:layerName(layerIndex)+" · копия",hidden:false}))
        option("media",next);selectLayer(layerIndex+1)
    }
    function deleteLayer(){
        if(!confirmRemove){confirmRemove=true;return}
        const next=layers.slice()
        clearTrackHistory()
        next.splice(layerIndex,1)
        selectLayer(Math.min(layerIndex,next.length-1))
        option("media",next)
    }
    function addMedia(url){
        if(!url.startsWith("file:///"))return
        const i=layers.length
        const slots=[[.5,.5],[.77,.5],[.23,.5],[.5,.25],[.5,.75],[.77,.25],[.23,.75],[.77,.75],[.23,.25]]
        const at=slots.find(pt=>layers.every(l=>l.hidden||Math.abs(l.cx-pt[0])>.2||Math.abs(l.cy-pt[1])>.2))??slots[i%slots.length]
        option("media",layers.concat([{url,size:.23,cx:at[0],cy:at[1],opacity:1,behind:false,start:0,end:total-1}]))
        selectLayer(i)
        option("enabled",true)
    }
    function importFiles(line){
        if(changedPath||busy||historyMode)return
        let result
        try{result=JSON.parse(line)}catch(e){status="Не удалось прочитать список файлов";return}
        if(result.error){status=result.error;return}
        if(result.urls?.length){
            status=""
            openTab(3)
            for(const url of result.urls)addMedia(url)
            toolsScroll.contentY=0
        }
        if(result.errors?.length)status="Недоступен файл "+result.errors[0]
    }
    Process {
        id:picker
        command:["/usr/bin/python","@DEPTH_HOME@/runtime/choose_media.py"]
        stdout:SplitParser{onRead:line=>root.importFiles(line)}
        onExited:code=>{if(code)root.status="Не удалось открыть «Файлы»"}
    }
    function mark(list) {
        markRedo=[]
        marks=list
        send("show")
    }
    function editDetail(active) {
        if(active===detailMode)return
        detailMode=active
        if(!colorTool)tool=active||!modelAvailable?"smart":"box"
        removeDetail=false;markRedo=[]
        if(marks.length)mark([])
    }
    property bool single: false
    property bool tracking:false
    property bool fullRebuild:false
    property bool fixedPatch:false
    readonly property bool useFixed:fixedPatch&&!fullRebuild&&(detailMode?reach!==0:!single)
    property bool confirmDiscard:false
    readonly property bool canRebuild:(existing||!!draft)&&built!=="[]"&&actions.some(a=>!a.single)
    function rebuild(value){
        fullRebuild=value
        if(value)fixedPatch=false
        else if(canRebuild)option("precise",builtPrecise)
    }
    property bool live: false
    property bool busy: true
    property bool failed: false
    property bool existing: false
    property bool confirmDelete: false
    property bool showMask: true
    property real overlayOpacity:.46
    property var actions: []
    property var undo: []
    property var redo: []
    property var options: ({strength:100,margin:0,feather:1,precise:false,enabled:true,targets:["clock","visualiser"]})
    property string built: "[]"
    property bool builtPrecise: false
    readonly property bool dirty: (fullRebuild&&canRebuild) || JSON.stringify(actions)!==built || (actions.some(a=>!a.single) && !!options.precise!==builtPrecise)
    readonly property bool subject:!!draft||(existing&&actions.length>0)
    readonly property bool canPreview: !dirty && !marks.length && (!!draft || existing || layers.length>0)
    readonly property bool changedPath: startedPath!==path
    readonly property var labels: ({clock:"Часы",visualiser:"Визуализаторы",media:"Плеер",weather:"Погода",lyrics:"Текст песни",resources:"Ресурсы",calendar:"Календарь",battery:"Батарея",photo:"Фото"})
    property int diameter:25
    property bool grid:true
    readonly property alias zoomArea:photo
    readonly property alias brushInput:input
    property bool byCard:false
    property string cardKey:""
    readonly property var cards:{
        const items=root.host?.widgets?.shownEntries??[]
        const counts={}
        return items.map((item,i)=>{
            const key=DepthInstances.key(item.entryIndex)
            const kind=item.widgetId
            const number=(counts[kind]??0)+1
            counts[kind]=number
            const name=widgetName(kind)+(items.filter(e=>e.widgetId===kind).length>1?" №"+number:"")
            return {key:key,kind:kind,name:name,entryIndex:item.entryIndex,slot:root.host.widgets.placements?.[item.entryIndex]}
        }).filter(c=>c.key)
    }
    readonly property var selectedCard:byCard?(cards.find(c=>c.key===cardKey)??cards[0]):null
    readonly property var localStyle:selectedCard?options.instances?.[selectedCard.key]:null
    readonly property bool behind:selectedCard?(localStyle?.enabled??selectedTarget(selectedCard.kind)):false
    function tune(field,value) {
        if(!selectedCard)return
        const rules=Object.assign({},options.instances??{})
        if(field==="reset")delete rules[selectedCard.key]
        else {
            const item=Object.assign({},localStyle??{})
            item[field]=value
            rules[selectedCard.key]=item
        }
        option("instances",rules)
    }
    function selectCard(uid) {
        byCard=true
        cardKey=uid
        if(canPreview)live=true
    }

    property string editingKey:""
    property int removedCount:0
    property bool entireCatalog:false
    readonly property var activeIds:[...new Set(["clock","visualiser"].concat((host.widgets?.shownEntries??[]).map(w=>w.widgetId)))]
    readonly property var widgetIds:[...new Set(activeIds.concat(WidgetCatalog.kinds.map(k=>k.id),["portfolio"]))]
    readonly property var extraIds:["@icons","@plugins"]
    function widgetName(key) {
        if(key==="@icons")return "Значки рабочего стола"
        if(key==="@plugins")return "Слои плагинов"
        if(key==="portfolio")return "Портфель"
        return labels[key] ?? WidgetCatalog.nameFor(key)
    }
    function selectedTarget(key) {
        const ids=options.targets
        return ids.includes(key)||(ids.includes("*")&&!extraIds.includes(key)&&!ids.includes("!"+key))
    }
    function toggleTarget(key) {
        const ids=options.targets
        const wildcard=ids.includes("*")&&!extraIds.includes(key)
        const token=wildcard?"!"+key:key
        const rest=ids.filter(k=>k!==key&&k!=="!"+key)
        option("targets",selectedTarget(key)===wildcard ? rest.concat([token]) : rest)
    }
    function targetText(ids) {
        if(!ids.includes("*"))return ids.map(k=>widgetName(k)).join(", ")||"Виджеты не выбраны"
        const excluded=ids.filter(k=>k.startsWith("!")).map(k=>widgetName(k.slice(1)))
        return (excluded.length?"Все, кроме: "+excluded.join(", "):"Все виджеты")+ids.filter(k=>extraIds.includes(k)).map(k=>" · "+widgetName(k)).join("")
    }
    function annotate(key,field,value) {
        if(busy||failed||changedPath)return
        busy=true
        status=""
        confirm=""
        editingKey=""
        worker.write(JSON.stringify({op:"annotate",key:key,field:field,value:value})+"\n")
    }
    function beginRename(v) {
        if(busy || v.kind==="draft")return
        confirm=""
        editingKey=v.key
        nameField.text=v.name
        Qt.callLater(()=>{nameField.forceActiveFocus();nameField.selectAll()})
    }
    property bool historyMode: false
    property var versions: []
    property string leftKey: ""
    property string rightKey: ""
    property string pair: ""
    property int compareFrame: 0
    property real divider: .5
    property string confirm: ""
    property real room: 0
    readonly property var rightVersion: versions.find(v=>v.key===rightKey)
    readonly property var leftVersion: versions.find(v=>v.key===leftKey)
    property bool previewLeft:false
    readonly property var previewVersion:previewLeft?leftVersion:rightVersion
    readonly property var previewOptions: historyMode ? (previewVersion?.options ?? options) : options
    function liveCompare(left) {
        const stop=live && previewLeft===left
        previewLeft=left
        live=!stop
        confirm=""
    }
    readonly property string previewDraft: historyMode ? (previewVersion?.manifest ?? "") : draft
    function title(v) {
        if(!v)return ""
        if(v.name)return v.name
        return ({current:"Текущая",draft:"Черновик",backup:"Резервная копия"})[v.kind] ?? v.date
    }
    function historyRequest(op, i) {
        if(busy||failed||changedPath)return
        busy=true
        confirm=""
        progress=0
        status=op==="restore"?"Проверяю и восстанавливаю…":""
        worker.write(JSON.stringify({op:op,i:i??compareFrame,left:leftKey,right:rightKey})+"\n")
    }
    function enterHistory() {
        if(busy||failed||changedPath)return
        live=false
        historyMode=true
        pair=""
        compareFrame=frame
        historyRequest("history")
    }
    function leaveHistory(preview) {
        if(busy)return
        live=false
        editingKey=""
        historyMode=false
        confirm=""
        status=""
        live=preview
    }
    function choose(key,left) {
        if(busy)return
        live=false
        const swap=left?rightKey===key:leftKey===key
        if(left) {
            if(swap)rightKey=leftKey
            leftKey=key
        } else {
            if(swap)leftKey=rightKey
            rightKey=key
        }
        historyRequest("compare")
    }
    function loadVersions(m) {
        versions=m.versions
        room=m.room
        live=false
        if(!versions.length){pair="";leftKey="";rightKey="";return}
        if(!versions.some(v=>v.key===leftKey))leftKey=versions[0].key
        if(!versions.some(v=>v.key===rightKey)||rightKey===leftKey)
            rightKey=(versions.find(v=>v.key!==leftKey&&v.pack!==root.leftVersion?.pack)??versions.find(v=>v.key!==leftKey)??versions[0]).key
        historyRequest("compare")
    }
    function send(op, i) {
        if (busy || failed || changedPath) return
        busy=true
        tracking=op==="build"||op==="follow"
        progress=0
        confirmDelete=false
        status=op==="build"?"Считаю маску…":op==="save"?"Сохраняю…":"Обновляю кадр…"
        worker.write(JSON.stringify({op:op,i:i??frame,actions:actions,options:options,full:fullRebuild,fixed:useFixed,cut:cut,correction:detailMode?{fixed:useFixed,marks:marks,clean:clean,erase:removeDetail,radius:reach}:null})+"\n")
    }
    readonly property var prompts: actions.filter(a=>a.i===frame && ["box","add","sub"].includes(a.tool))
    function variant(n) {
        const pt=prompts[0]
        if(pt)change(actions.map(a=>a===pt?Object.assign({},a,{variant:n}):a))
    }
    function option(key,value) {
        let o=Object.assign({},options)
        o[key]=value
        options=o
    }
    function change(next) {
        if(busy || failed || historyMode) return
        live=false
        undo=undo.slice(-59).concat([actions]); redo=[]
        actions=next
        send("show")
    }
    function revert(forward) {
        if(trackVisible){restoreTrack(forward);return}
        if(busy || failed || historyMode) return
        if(detailMode){
            if(forward&&markRedo.length){marks=marks.concat([markRedo[markRedo.length-1]]);markRedo=markRedo.slice(0,-1)}
            else if(!forward&&marks.length){markRedo=markRedo.concat([marks[marks.length-1]]);marks=marks.slice(0,-1)}
            else return
            send("show");return
        }
        const stack=forward?redo:undo
        if(!stack.length)return
        const next=stack[stack.length-1]
        if(forward){undo=undo.concat([actions]);redo=redo.slice(0,-1)}
        else{redo=redo.concat([actions]);undo=undo.slice(0,-1)}
        actions=next
        live=false
        send("show")
    }
    function consume(line) {
        let m
        try { m=JSON.parse(line) } catch(e) { return }
        if(m.removed!==undefined)removedCount=m.removed
        if(m.backend)backend=m.backend
        if(m.error) {status=m.error;if(historyMode)pair=""}
        else if(m.status) status=m.status
        else if(m.ready) status=""
        if(m.reset){
            single=false;confirmDelete=false
            draft="";marks=[];missed=[];undo=[];redo=[];markRedo=[]
            confirmDiscard=false;fullRebuild=false;fixedPatch=false
            live=false;detailMode=false;tool=modelAvailable?"box":"smart";layerIndex=-1
            status="Черновик удалён"
        }
        if(m.modelAvailable!==undefined){
            modelAvailable=m.modelAvailable
            tool=modelAvailable?"box":"smart"
        }
        if(m.stamps)stamps=m.stamps
        if(m.total) total=m.total
        if(m.options) {options=m.options;builtPrecise=!!options.precise}
        if(m.actions) { actions=m.actions; built=JSON.stringify(actions) }
        if(m.existing!==undefined){
            existing=m.existing
            if(subject){
                tool="smart";detailMode=true
                openTab(1)
            }else if(layers.length){
                selectLayer(stackOrder.find(i=>i>=0))
                openTab(3)
            }
        }
        if(m.progress) progress=m.progress
        if(m.view) {cut=!!m.cut;view=m.view;frame=m.i; timeline.value=m.i}
        if(m.missed!==undefined){missed=m.missed;marks=[];markRedo=[];detailMode=true;tool="smart";mediaMode=false}
        if(m.draft) {fullRebuild=false;fixedPatch=false;confirmDiscard=false;missed=m.missed??[];fxMode=false;markRedo=[];draft=m.draft; builtPrecise=!!options.precise; built=JSON.stringify(actions); undo=[];redo=[];live=!changedPath}
        if(m.fatal) failed=true
        if(m.ready || m.fatal)busy=false
        if(m.versions)loadVersions(m)
        if(m.pair){pair=m.pair;compareFrame=m.i;historyTime.value=m.i}
        if(m.saved)host.showPage("")
        if(m.ready||m.fatal)tracking=false
    }
    Component.onCompleted: {
        startedPath=path
        worker.command=["@DEPTH_HOME@/runtime/start",startedPath]
        worker.running=true
    }
    onChangedPathChanged: if(changedPath)live=false
    Process {
        id: worker
        stdinEnabled:true
        stdout: SplitParser {onRead: line=>root.consume(line)}
        onExited: (code,exitStatus)=>{
            if (!root.failed && root.host?.page==="depth") {
                root.busy=false;root.failed=true;root.status="Обработка остановлена";root.tracking=false
            }
        }
    }

    Rectangle {
        id: bench
        parent: root.host
        visible: !root.historyMode && !root.changedPath && !root.live && root.host.open && root.host.page==="depth"
        x:root.host.cardX
        readonly property real padding:Math.max(0,Math.min(58,root.host.cardY-(root.host.contentTop??0),root.host.height-root.host.cardY-root.host.height*root.host.cardScale-8))
        y:root.host.cardY-padding
        width:root.host.width*root.host.cardScale
        height:root.host.height*root.host.cardScale+padding*2
        radius:Tokens.rounding.medium;color:Colours.palette.surfaceContainer
        enabled:!root.busy&&!root.failed
        RowLayout {
            x:14;y:5;width:parent.width-28;height:42
            IconAction{symbol:"undo";hint:"Отменить";enabled:root.canUndo;opacity:enabled?1:.3;onClicked:root.revert(false)}
            IconAction{symbol:"redo";hint:"Повторить";enabled:root.canRedo;opacity:enabled?1:.3;onClicked:root.revert(true)}
            Item{Layout.fillWidth:true}
            IconAction{symbol:"remove";hint:"Уменьшить";onClicked:photo.scroll(-1,stage.width/2,stage.height/2)}
            Btn{label:Math.round(photo.unit*100)+"%";Layout.fillWidth:false;onClicked:photo.setScale(1)}
            IconAction{symbol:"add";hint:"Увеличить";onClicked:photo.scroll(1,stage.width/2,stage.height/2)}
            Btn{label:"Вписать";selected:photo.level===0;Layout.fillWidth:false;onClicked:photo.setScale(0)}
            IconAction{symbol:"grid_on";hint:"Сетка от 800%";checked:root.grid;onClicked:root.grid=!root.grid}
        }
        Column {
            x:6;anchors.verticalCenter:parent.verticalCenter;spacing:3
            Repeater {
                model:root.toolbox
                delegate:Rectangle {
                    id:toolButton
                    required property var modelData
                    readonly property bool current:root.tool===modelData[0]
                    width:46;height:Math.max(26,Math.min(46,(bench.height-134)/root.toolbox.length));radius:8
                    color:current?Colours.palette.primary:toolTap.containsMouse?Colours.palette.secondaryContainer:"transparent"
                    MaterialIcon{anchors.centerIn:parent;text:toolButton.modelData[1];fontStyle:Tokens.font.icon.large;color:toolButton.current?Colours.palette.onPrimary:Colours.palette.onSurface}
                    QQC.ToolTip.visible:toolTap.containsMouse;QQC.ToolTip.delay:400;QQC.ToolTip.text:modelData[2]
                    activeFocusOnTab:true;Accessible.name:modelData[2];Accessible.role:Accessible.Button
                    Keys.onReturnPressed:root.chooseTool(modelData[0])
                    border.width:activeFocus?1:0;border.color:Colours.palette.onSurface
                    MouseArea{id:toolTap;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:root.chooseTool(toolButton.modelData[0])}
                }
            }
        }
        RowLayout {
            x:58;y:parent.height-50;width:parent.width-76;height:46
            visible:root.total>1;enabled:!root.marks.length
            IconAction{symbol:"chevron_left";hint:"Предыдущий кадр";enabled:root.frame>0;onClicked:root.send("show",root.frame-1)}
            Range{id:timeline;from:0;to:Math.max(1,root.total-1);onPressedChanged:if(!pressed&&Math.round(value)!==root.frame)root.send("show",Math.round(value))}
            IconAction{symbol:"chevron_right";hint:"Следующий кадр";enabled:root.frame+1<root.total;onClicked:root.send("show",root.frame+1)}
            NumberBox{title:"Кадр";current:Math.round(timeline.value)+1;low:1;high:root.total;onEntered:n=>root.send("show",n-1)}
            StyledText{text:"/ "+root.total;font:Tokens.font.label.large}
        }
    }
    Rectangle {
        id: stage
        parent: bench
        x:58;y:52
        width:Math.max(1,bench.width-66);height:Math.max(1,bench.height-(root.total>1?106:60))
        color:root.cut?"#191b20":Colours.palette.surfaceContainerLowest
        clip:true
        MouseArea {
            anchors.fill:parent
            acceptedButtons:Qt.AllButtons
            onWheel:w=>photo.scroll(w.angleDelta.y,w.x,w.y)
        }
        Item {
            id: photo
            property real level:0
            property real panX:0
            property real panY:0
            readonly property real fit:Math.min(stage.width/Math.max(1,base.sourceSize.width),stage.height/Math.max(1,base.sourceSize.height))
            readonly property real unit:level || fit
            width:base.sourceSize.width*unit
            height:base.sourceSize.height*unit
            x:Math.round((stage.width-width)/2+panX)
            y:Math.round((stage.height-height)/2+panY)
            function pan(dx,dy) {
                const rx=Math.max(0,(width-stage.width)/2),ry=Math.max(0,(height-stage.height)/2)
                panX=Math.min(rx,Math.max(-rx,dx));panY=Math.min(ry,Math.max(-ry,dy))
            }
            function setScale(value,px=stage.width/2,py=stage.height/2) {
                if(input.pressed||!unit||!base.sourceSize.width)return
                const newScale=value<=0?0:Math.min(32,value)
                const ratio=(newScale||fit)/unit
                const dx=(px-stage.width/2)*(1-ratio)+panX*ratio
                const dy=(py-stage.height/2)*(1-ratio)+panY*ratio
                level=newScale
                pan(dx,dy)
            }
            function scroll(delta,px,py) {
                const stops=[1,2,3,4,6,8,12,16,24,32]
                const n=delta>0?stops.find(z=>z>unit+.001)??32:stops.reverse().find(z=>z<unit-.001)??0
                setScale(n<=fit?0:n,px,py)
            }
            Image {id:base;visible:!root.cut;anchors.fill:parent;cache:false;smooth:photo.unit<2;source:root.view?root.view+"-frame.png":""}
            Image {anchors.fill:parent;cache:false;smooth:photo.unit<2;source:root.view?root.view+".png":"";opacity:root.cut?1:root.showMask?root.overlayOpacity:0}
            Repeater {
                model:(root.detailMode?root.marks:root.actions).filter(a=>a.i===root.frame && ["add","sub"].includes(a.tool))
                delegate: Rectangle {
                    required property var modelData
                    visible:root.showMask&&!root.cut
                    width:15;height:15;radius:8
                    color:modelData.tool==="add"?"#38b581":"#e04755"
                    border.width:2;border.color:"white"
                    x:modelData.xy[0]*photo.width-7.5;y:modelData.xy[1]*photo.height-7.5
                }
            }
            Rectangle {
                visible: input.kind==="box" && input.stroke.length===4
                x:Math.min(input.stroke[0]??0,input.stroke[2]??0)*photo.width
                y:Math.min(input.stroke[1]??0,input.stroke[3]??0)*photo.height
                width:Math.abs((input.stroke[0]??0)-(input.stroke[2]??0))*photo.width
                height:Math.abs((input.stroke[1]??0)-(input.stroke[3]??0))*photo.height
                border.width:2;border.color:"white";color:"#22ffb338"
            }
            // Paint only the viewport, including at 32:1. The source textures
            // stay at mask resolution and never grow with the magnification.
            Canvas {
                id:trail
                x:-photo.x;y:-photo.y
                width:stage.width;height:stage.height
                readonly property real unit:photo.unit
                readonly property bool grid:root.grid && unit>=8
                onXChanged:requestPaint()
                onYChanged:requestPaint()
                onUnitChanged:requestPaint()
                onGridChanged:requestPaint()
                onPaint:{
                    const c=getContext("2d");c.clearRect(0,0,width,height)
                    if(grid) {
                        c.lineWidth=1;c.strokeStyle="rgba(0,0,0,0.35)"
                        c.beginPath()
                        for(let i=photo.x+Math.max(0,Math.ceil(-photo.x/unit))*unit;i<Math.min(width,photo.x+photo.width);i+=unit) {
                            c.moveTo(i+.5,photo.y);c.lineTo(i+.5,photo.y+photo.height)
                        }
                        for(let j=photo.y+Math.max(0,Math.ceil(-photo.y/unit))*unit;j<Math.min(height,photo.y+photo.height);j+=unit) {
                            c.moveTo(photo.x,j+.5);c.lineTo(photo.x+photo.width,j+.5)
                        }
                        c.stroke()
                    }
                    if(!input.stroke.length||!["lasso","smart","paint","erase"].includes(input.kind))return
                    c.lineWidth=input.kind==="lasso"?2:root.diameter*unit;c.lineCap="round";c.lineJoin="round"
                    c.strokeStyle=input.kind==="lasso"?"#ffffff":input.kind==="smart"?"#45ffffff":input.kind==="paint"?"#c5ffb338":"#c5dc4253"
                    c.beginPath()
                    for(let i=0;i<input.stroke.length;i+=2){
                        let sx=photo.x+input.stroke[i]*photo.width,sy=photo.y+input.stroke[i+1]*photo.height
                        if(i)c.lineTo(sx,sy);else c.moveTo(sx,sy)
                    }
                    if(input.kind==="lasso"){c.closePath();c.fillStyle="rgba(60,200,215,.15)";c.fill()}
                    c.stroke()
                }
            }
            MouseArea {
                id:input
                anchors.fill:parent
                acceptedButtons:Qt.LeftButton|Qt.RightButton|Qt.MiddleButton
                hoverEnabled:true
                property var stroke:[]
                property string kind
                property point origin
                cursorShape:kind==="pan"&&pressed?Qt.ClosedHandCursor:Qt.CrossCursor
                function pair(m){
                    let u=Math.max(0,Math.min(1,m.x/width)),v=Math.max(0,Math.min(1,m.y/height))
                    if(kind==="smart"||kind==="paint"||kind==="erase"){
                        const w=base.sourceSize.width,h=base.sourceSize.height
                        u=(Math.min(w-1,Math.floor(u*w))+.5)/w
                        v=(Math.min(h-1,Math.floor(v*h))+.5)/h
                    }
                    return [u,v]
                }
                onWheel:w=>photo.scroll(w.angleDelta.y,w.x+photo.x,w.y+photo.y)
                onPressed:m=>{
                    if(root.busy||root.failed||root.changedPath){m.accepted=false;return}
                    kind=m.button===Qt.MiddleButton||root.tool==="pan"?"pan":m.button===Qt.RightButton?(!root.modelAvailable||["smart","wand","paint","erase"].includes(root.tool)?"erase":"sub"):root.tool
                    origin=Qt.point(m.x,m.y)
                    if(kind!=="pan")stroke=pair(m)
                }
                onPositionChanged:m=>{
                    if(!pressed)return
                    if(kind==="pan")photo.pan(photo.panX+m.x-origin.x,photo.panY+m.y-origin.y)
                    else if(kind==="box")stroke=stroke.slice(0,2).concat(pair(m))
                    else if(kind==="lasso"||kind==="smart"||kind==="paint"||kind==="erase"){stroke=stroke.concat(pair(m));trail.requestPaint()}
                }
                onCanceled:{stroke=[];trail.requestPaint()}
                onReleased:m=>{
                    if(!stroke.length)return
                    if(kind==="lasso"||kind==="smart"||kind==="paint"||kind==="erase")stroke=stroke.concat(pair(m))
                    if(kind==="box" && (stroke.length!==4 || Math.abs(stroke[0]-stroke[2])<.005 || Math.abs(stroke[1]-stroke[3])<.005)){kind="add";stroke=stroke.slice(0,2);root.tool="add"}
                    root.showMask=true
                    const point={i:root.frame,tool:kind,xy:stroke,diameter:root.diameter,single:root.single,tolerance:root.tolerance}
                    if(kind==="lasso"&&stroke.length<6){root.status="Обведите деталь петлёй";stroke=[];trail.requestPaint();return}
                    if(root.detailMode)root.mark((kind==="box"?[]:root.marks).concat([point]))
                    else root.change(root.actions.concat([point]))
                    if(kind==="box")root.tool="add"
                    stroke=[];trail.requestPaint()
                }
                Rectangle {
                    visible:input.containsMouse && ["smart","paint","erase"].includes(root.tool)
                    color:"transparent";border.color:"white";border.width:2
                    width:root.diameter*photo.unit;height:width;radius:root.diameter===1?0:width/2
                    x:(Math.floor(input.mouseX/photo.unit)+.5)*photo.unit-width/2
                    y:(Math.floor(input.mouseY/photo.unit)+.5)*photo.unit-height/2
                }
            }
        }
        StyledText { anchors.centerIn:parent;visible:!root.view;text:root.status }
    }

    Rectangle {
        id: comparison
        parent: root.host
        visible: root.historyMode && !root.live && !root.changedPath && root.host.open && root.host.page==="depth"
        x:root.host.cardX; y:root.host.cardY
        width:root.host.width*root.host.cardScale
        height:root.host.height*root.host.cardScale
        radius:root.host.cardRadius
        color:"#202634"
        clip:true
        property real zoom:1
        property real shiftX:0
        property real shiftY:0
        function reset() {zoom=1;shiftX=0;shiftY=0;root.divider=.5}
        onVisibleChanged: if(!visible)reset()
        Item {
            id: compareImage
            width:comparison.width*comparison.zoom
            height:comparison.height*comparison.zoom
            x:(comparison.width-width)/2+comparison.shiftX
            y:(comparison.height-height)/2+comparison.shiftY
            Image {anchors.fill:parent;fillMode:Image.PreserveAspectFit;cache:false;source:root.pair?root.pair+"b.png":""}
            Rectangle {
                height:parent.height
                width:Math.max(0,comparison.width*root.divider-compareImage.x)
                clip:true
                color:comparison.color
                Image {width:compareImage.width;height:compareImage.height;fillMode:Image.PreserveAspectFit;cache:false;source:root.pair?root.pair+"a.png":""}
            }
        }
        Rectangle {
            visible:!!root.pair && root.leftKey!==root.rightKey
            x:comparison.width*root.divider-1
            width:2;height:parent.height;color:"#f4f3ef"
            Rectangle {
                anchors.centerIn:parent
                width:42;height:42;radius:21;color:Colours.palette.primary
                StyledText {anchors.centerIn:parent;text:"‹  ›";font:Tokens.font.title.large;color:Colours.palette.onPrimary}
            }
        }
        Repeater {
            model:root.pair?(root.leftKey===root.rightKey?1:2):0
            delegate:Rectangle {
                required property int index
                x:index?comparison.width-width-16:16;y:16
                color:"#da151922";radius:18;height:36;width:Math.min(label.implicitWidth+32,comparison.width*.46)
                StyledText {
                    id:label
                    anchors.centerIn:parent;width:parent.width-32;elide:Text.ElideRight;color:"white";font:Tokens.font.label.large
                    text:(index?"Б   ":"А   ")+root.title(index?root.rightVersion:root.leftVersion)
                }
            }
        }
        StyledText {visible:!root.pair;anchors.centerIn:parent;color:"white";text:root.busy?"Загрузка…":root.status||"Нет сохранённых масок"}
        MouseArea {
            anchors.fill:parent
            acceptedButtons:Qt.AllButtons
            cursorShape:Qt.SplitHCursor
            property point origin
            function move(m){root.divider=Math.max(0,Math.min(1,m.x/width))}
            onPressed:m=>{origin=Qt.point(m.x,m.y);if(m.button===Qt.LeftButton)move(m)}
            onPositionChanged:m=>{
                if(!pressed)return
                if(m.buttons & Qt.LeftButton)move(m)
                else {
                    const dx=width*(comparison.zoom-1)/2,dy=height*(comparison.zoom-1)/2
                    comparison.shiftX=Math.min(dx,Math.max(-dx,comparison.shiftX+m.x-origin.x))
                    comparison.shiftY=Math.min(dy,Math.max(-dy,comparison.shiftY+m.y-origin.y))
                    origin=Qt.point(m.x,m.y)
                }
            }
            onDoubleClicked:comparison.reset()
            onWheel:wheel=>{
                const z=Math.min(4,Math.max(1,comparison.zoom*(wheel.angleDelta.y>0?1.25:.8)))
                const ratio=z/comparison.zoom
                comparison.shiftX=ratio*comparison.shiftX+(1-ratio)*(wheel.x-width/2)
                comparison.shiftY=ratio*comparison.shiftY+(1-ratio)*(wheel.y-height/2)
                comparison.zoom=z
                if(z===1){comparison.shiftX=0;comparison.shiftY=0}
            }
        }
    }

    Item {
        parent:root.host
        visible:root.live&&!root.fxMode&&!root.mediaMode&&root.byCard&&!root.historyMode&&root.host.page==="depth"&&root.host.open
        x:root.host.cardX;y:root.host.cardY
        width:root.host.width*root.host.cardScale
        height:root.host.height*root.host.cardScale
        clip:true
        Repeater {
            model:root.cards
            delegate:Rectangle {
                id:pick
                required property var modelData
                readonly property var cell:modelData.slot
                readonly property bool active:root.selectedCard?.key===modelData.key
                readonly property real factor:root.host.cardScale
                visible:!!cell
                x:(cell?.col??0)*WidgetGrid.unit*factor
                y:(cell?.row??0)*WidgetGrid.unit*factor
                width:Math.max(0,((cell?.w??0)*WidgetGrid.unit-WidgetGrid.gap)*factor)
                height:Math.max(0,((cell?.h??0)*WidgetGrid.unit-WidgetGrid.gap)*factor)
                color:"transparent";radius:Tokens.rounding.medium
                border.width:active?3:1
                border.color:active?Colours.palette.primary:Qt.alpha(Colours.palette.onSurface,.45)
                Rectangle {
                    visible:pick.active||selectMouse.containsMouse
                    x:4;y:4;radius:12
                    height:26;width:Math.min(parent.width-8,tag.implicitWidth+20)
                    color:Colours.palette.primary
                    StyledText{id:tag;anchors.centerIn:parent;width:parent.width-12;elide:Text.ElideRight;text:pick.modelData.name;color:Colours.palette.onPrimary;font:Tokens.font.label.medium}
                }
                MouseArea{
                    id:selectMouse
                    anchors.fill:parent
                    hoverEnabled:true;cursorShape:Qt.PointingHandCursor
                    onClicked:root.selectCard(pick.modelData.key)
                }
            }
        }
    }

    Item {
        parent:root.host
        visible:root.host.page==="depth"&&root.picking&&root.fxMode&&root.live&&!root.historyMode
        x:root.host.cardX;y:root.host.cardY
        width:root.host.width*root.host.cardScale
        height:root.host.height*root.host.cardScale
        ShaderEffectSource{anchors.fill:parent;sourceItem:root.picking?root.pickWall:null;live:true}
        MouseArea{
            anchors.fill:parent;cursorShape:Qt.CrossCursor
            acceptedButtons:Qt.LeftButton|Qt.RightButton
            onClicked:m=>{
                if(m.button===Qt.RightButton)root.picking=false
                else root.samplePoint(m.x/width,m.y/height)
            }
        }
    }
    Rectangle {
        id:band
        parent:root.host
        visible:root.trackVisible&&root.host.page==="depth"&&root.host.open
        enabled:!root.busy&&!root.failed
        x:root.host.insetLeft+root.host.margin
        width:root.host.width-root.host.insetLeft-root.host.insetRight-3*root.host.margin-root.host.drawerWidth
        y:root.host.height-root.host.margin-root.host.insetBottom-height
        height:root.bandHeight;radius:12;color:Colours.palette.surfaceContainer
        MouseArea{anchors.fill:parent}
        RowLayout{
            anchors.left:parent.left;anchors.right:parent.right
            anchors.leftMargin:12;anchors.rightMargin:12;y:5;height:38;spacing:4
            IconAction{symbol:root.running?"pause":"play_arrow";hint:root.running?"Пауза":"Воспроизвести";onClicked:root.running=!root.running}
            IconAction{symbol:"skip_previous";hint:"Предыдущий ключ";enabled:root.keys.length>0;opacity:enabled?1:.4;onClicked:root.jumpKey(-1)}
            IconAction{symbol:"chevron_left";hint:"На кадр назад";onClicked:root.scrub(root.playhead-1)}
            NumberBox{title:"Кадр анимации";low:1;high:root.countFrames;current:root.playhead+1;onEntered:n=>root.scrub(n-1)}
            StyledText{text:"/ "+root.countFrames;font:Tokens.font.label.large}
            IconAction{symbol:"chevron_right";hint:"На кадр вперёд";onClicked:root.scrub(root.playhead+1)}
            IconAction{symbol:"skip_next";hint:"Следующий ключ";enabled:root.keys.length>0;opacity:enabled?1:.4;onClicked:root.jumpKey(1)}
            StyledText{visible:band.width>1170;text:(root.playMs/1000).toFixed(2)+" с";font:Tokens.font.label.large;Layout.preferredWidth:78}
            Item{Layout.fillWidth:true}
            Btn{label:root.exact?"Удалить ключ":"+  Ключ";Layout.fillWidth:false;selected:!!root.exact;onClicked:root.toggleKey()}
            IconAction{visible:band.width>945;symbol:"content_copy";hint:"Скопировать состояние";onClicked:root.copyKey()}
            IconAction{visible:band.width>945;symbol:"content_paste";hint:"Вставить ключ";enabled:root.copiedPose?.id===root.channel;opacity:enabled?1:.35;onClicked:root.pasteKey()}
            IconAction{symbol:"undo";hint:"Отменить";enabled:!!root.keyUndo.length;opacity:enabled?1:.35;onClicked:root.restoreTrack(false)}
            IconAction{symbol:"redo";hint:"Повторить";enabled:!!root.keyRedo.length;opacity:enabled?1:.35;onClicked:root.restoreTrack(true)}
            Item{Layout.fillWidth:true}
            Btn{label:"Кривая";selected:root.curveOpen;Layout.fillWidth:false;onClicked:{
                if(!root.curveOpen&&root.channel==="all"){
                    const id=Object.keys(root.lanes).find(k=>root.lanes[k].keys.length>=2)??root.channelIds[0]
                    root.selectChannel(root.layerIndex,id)
                }
                root.curveOpen=!root.curveOpen
            }}
            Btn{label:(Array.isArray(root.easing)?"Своя":DepthMotion.modes[root.easing])+"  ▾";Layout.fillWidth:false;onClicked:curveMenu.open()
                QQC.Menu{
                    id:curveMenu
                    y:-implicitHeight
                    Repeater{
                        model:DepthMotion.modes
                        delegate:QQC.MenuItem{
                            required property int index
                            required property string modelData
                            text:modelData
                            onTriggered:root.setEase(index)
                        }
                    }
                }
            }
            IconAction{symbol:"repeat";checked:root.cycling;hint:"Сгладить переход от последнего ключа к первому";enabled:!!root.keys.length;onClicked:root.toggleCycle()}
            IconAction{visible:band.width>1050;symbol:"zoom_out";hint:"Уменьшить шкалу";onClicked:root.magnification=Math.max(1,root.magnification/2)}
            IconAction{visible:band.width>1050;symbol:"zoom_in";hint:"Увеличить шкалу";onClicked:root.magnification=Math.min(16,root.magnification*2)}
        }
        DepthTracks{
            id:tracks
            x:8;y:48;page:root
            width:parent.width-16-(curvePane.visible?curvePane.width+8:0)
            height:parent.height-y-6
        }
        DepthCurve{
            id:curvePane
            page:root;visible:root.curveOpen
            x:parent.width-width-8;y:48
            width:Math.min(358,Math.max(240,parent.width*.30));height:parent.height-y-6
        }
    }
    Item {
        id:placement
        parent:root.host
        visible:!root.running&&root.live&&root.mediaMode&&!root.playInterval&&!root.historyMode&&root.host.page==="depth"&&root.host.open&&root.layers.length>0
        x:root.host.cardX;y:root.host.cardY
        width:root.host.width*root.host.cardScale
        height:root.host.height*root.host.cardScale
        clip:true
        Repeater {
            model:root.layers.length
            delegate:Rectangle {
                id:edge
                required property int index
                readonly property var spec:DepthMotion.value(root.layers[index],root.trackVisible?root.playhead:(root.mediaHost?.frame??root.frame),root.countFrames)
                rotation:spec?.angle??0
                objectName:"edge_"+index
                readonly property real ratio:root.mediaHost?.ratio(index)??1
                readonly property bool current:root.layerIndex===index
                visible:!!spec&&!spec.hidden&&(current||!root.mediaHost||root.mediaHost.displayed(index))
                color:"transparent"
                border.width:current?2:drag.containsMouse?1:0
                border.color:Colours.palette.primary
                width:placement.width*(spec?.size??.2)*Math.min(1,ratio)
                height:placement.width*(spec?.size??.2)*Math.min(1,1/ratio)
                x:(spec?.cx??.5)*placement.width-width/2
                y:(spec?.cy??.5)*placement.height-height/2
                z:root.layers.length-root.stackOrder.indexOf(index)
                MouseArea{
                    id:drag
                    anchors.fill:parent
                    hoverEnabled:true;cursorShape:Qt.SizeAllCursor
                    property point offset
                    onPressed:m=>{
                        root.selectLayer(edge.index)
                        const pos=mapToItem(placement,m.x,m.y)
                        offset=Qt.point(pos.x-edge.spec.cx*placement.width,pos.y-edge.spec.cy*placement.height)
                    }
                    onPositionChanged:m=>{
                        if(!pressed)return
                        const hit=mapToItem(placement,m.x,m.y)
                        const pos=Qt.point(hit.x-offset.x,hit.y-offset.y)
                        root.changeLayer(edge.index,{cx:Math.max(0,Math.min(1,pos.x/placement.width)),cy:Math.max(0,Math.min(1,pos.y/placement.height))})
                    }
                    onWheel:w=>{root.selectLayer(edge.index);root.patchLayer("size",Math.max(.03,Math.min(1,edge.spec.size+(w.angleDelta.y>0?.02:-.02))))}
                }
                Rectangle {
                    visible:edge.current
                    anchors.horizontalCenter:parent.horizontalCenter
                    y:-33;width:20;height:20;radius:10;color:Colours.palette.primary
                    Rectangle{anchors.horizontalCenter:parent.horizontalCenter;y:height+6;width:2;height:14;color:parent.color}
                    MouseArea {
                        anchors.fill:parent;cursorShape:Qt.CrossCursor;preventStealing:true
                        property real originAngle
                        property real previous
                        function degrees(m){
                            const point=mapToItem(placement,m.x,m.y)
                            return Math.atan2(point.y-edge.spec.cy*placement.height,point.x-edge.spec.cx*placement.width)*180/Math.PI
                        }
                        onPressed:m=>{originAngle=edge.spec.angle??0;previous=degrees(m)}
                        onPositionChanged:m=>{
                            if(!pressed)return
                            const angle=degrees(m)
                            originAngle+=(angle-previous+540)%360-180
                            previous=angle
                            const step=(m.modifiers&Qt.ShiftModifier)?15:1
                            root.patchLayer("angle",Math.max(-3600,Math.min(3600,Math.round(originAngle/step)*step)))
                        }
                    }
                }
                Rectangle {
                    visible:edge.current;anchors.bottom:parent.bottom;anchors.right:parent.right
                    width:16;height:16;radius:3;color:Colours.palette.primary
                    MouseArea {
                        anchors.fill:parent;cursorShape:Qt.SizeFDiagCursor
                        onPositionChanged:m=>{
                            if(!pressed)return
                            const p=mapToItem(edge,m.x,m.y)
                            root.patchLayer("size",Math.max(.03,Math.min(1,2*Math.max(p.x-edge.width/2,p.y-edge.height/2)/placement.width)))
                        }
                    }
                }
            }
        }
    }
    component NumberBox:Rectangle {
        id:box
        required property real current
        required property real low
        required property real high
        property real step:1
        property string title:""
        signal entered(real number)
        implicitWidth:63;implicitHeight:32;radius:6
        color:Colours.palette.surfaceContainerHighest
        border.width:1;border.color:entry.activeFocus?Colours.palette.primary:Colours.palette.outlineVariant
        function sync(){entry.text=String(Math.round(current*1000)/1000)}
        onCurrentChanged:if(!entry.activeFocus)sync()
        Component.onCompleted:sync()
        TextInput{
            id:entry
            property string savedText:String(box.current)
            objectName:"value_"+box.title
            Accessible.name:box.title
            anchors.fill:parent;horizontalAlignment:TextInput.AlignHCenter;verticalAlignment:TextInput.AlignVCenter
            color:Colours.palette.onSurface;font:Tokens.font.label.large
            selectByMouse:true;clip:true;maximumLength:10
            onActiveFocusChanged:{
                if(activeFocus){root.focusField=entry;selectAll()}
                else{
                    if(root.focusField===entry)root.focusField=null
                    const value=Number(text.trim().replace(",","."))
                    if(text.trim()!==""&&isFinite(value)&&Math.abs(value-box.current)>.0005){
                        const v=box.low+Math.round((value-box.low)/box.step)*box.step
                        box.entered(Math.min(box.high,Math.max(box.low,v)))
                    }
                    box.sync()
                }
            }
            onAccepted:focus=false
            Keys.onEscapePressed:{box.sync();focus=false}
        }
    }
    component LaneButton:Item{
        id:laneBtn
        required property string laneId
        visible:root.trackVisible
        implicitWidth:25;implicitHeight:31
        readonly property var points:root.lanes[laneId]?.keys??[]
        Rectangle{
            anchors.centerIn:parent;width:12;height:12;rotation:45
            color:laneBtn.points.some(k=>k.at===root.playhead)?Colours.palette.primary:"transparent"
            border.width:2;border.color:laneBtn.points.length?Colours.palette.primary:Colours.palette.onSurfaceVariant
        }
        QQC.ToolTip.visible:tapLane.containsMouse
        QQC.ToolTip.delay:400
        QQC.ToolTip.text:DepthMotion.labels[laneId]+" · ключ"
        MouseArea{
            id:tapLane;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor
            onClicked:{root.finishField();root.selectChannel(root.layerIndex,laneBtn.laneId);root.toggleKey()}
        }
    }
    component Param:RowLayout{
        id:param
        property string laneId:""
        LaneButton{laneId:param.laneId;visible:root.trackVisible&&!!laneId}
        required property string label
        required property real current
        required property real low
        required property real high
        property real step:1
        property real sliderLow:low
        property real sliderHigh:high
        signal edited(real number)
        Note{text:param.label;Layout.preferredWidth:Math.min(158,root.width*.40);Layout.fillWidth:false;font:Tokens.font.label.large}
        readonly property bool animatedFx:!root.advanced&&laneId.startsWith("fx.")&&!!root.lanes[laneId]
        Btn{visible:param.animatedFx;label:"Изменить анимацию";onClicked:root.openAnimatedFx(param.laneId)}
        Range{visible:!param.animatedFx;from:param.sliderLow;to:param.sliderHigh;stepSize:param.step;value:param.current;onMoved:param.edited(Math.round(value*1000)/1000)}
        NumberBox{visible:!param.animatedFx;title:param.label;low:param.low;high:param.high;step:param.step;current:param.current;onEntered:n=>param.edited(n)}
    }
    component IconAction:Rectangle {
        id:control
        required property string symbol
        required property string hint
        property bool checked:false
        signal clicked()
        implicitWidth:32;implicitHeight:34;radius:9
        color:pointer.containsMouse?Colours.palette.surfaceContainerHighest:"transparent"
        MaterialIcon {
            anchors.centerIn:parent;text:control.symbol;fontStyle:Tokens.font.icon.large
            color:control.checked?Colours.palette.primary:Colours.palette.onSurfaceVariant
            fill:control.checked?1:0
        }
        Accessible.name:hint
        Accessible.role:Accessible.Button
        QQC.ToolTip.visible:pointer.containsMouse
        QQC.ToolTip.text:hint
        QQC.ToolTip.delay:350
        MouseArea{id:pointer;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onPressed:root.finishField();onClicked:control.clicked()}
    }

    component Check:Rectangle{
        id:check
        required property string label
        required property bool checked
        signal clicked()
        implicitWidth:checkBody.implicitWidth+20;implicitHeight:36;radius:8
        Layout.fillWidth:true
        activeFocusOnTab:true
        color:checked?Colours.palette.secondaryContainer:Colours.palette.surfaceContainerHigh
        border.width:activeFocus?1:0;border.color:Colours.palette.primary
        Accessible.role:Accessible.CheckBox;Accessible.name:label;Accessible.checked:checked
        Accessible.onPressAction:clicked()
        Keys.onSpacePressed:clicked()
        Row{
            id:checkBody;spacing:6;anchors.centerIn:parent
            MaterialIcon{text:check.checked?"check_box":"check_box_outline_blank";color:Colours.palette.primary}
            StyledText{text:check.label;font:Tokens.font.label.large;anchors.verticalCenter:parent.verticalCenter}
        }
        MouseArea{anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:check.clicked()}
    }
    component Btn: Rectangle {
        id: btn
        required property string label
        property bool selected:false
        signal clicked()
        implicitHeight:36
        activeFocusOnTab:true
        Accessible.name:label
        Accessible.role:Accessible.Button
        Keys.onSpacePressed:clicked()
        Keys.onReturnPressed:clicked()
        border.width:activeFocus?1:0
        border.color:Colours.palette.onSurface
        implicitWidth:caption.implicitWidth+20
        Layout.fillWidth:true
        radius:8
        color:selected?Colours.palette.primary:tap.containsMouse?Colours.palette.secondaryContainer:Colours.palette.surfaceContainerHigh
        opacity:enabled?1:.42
        StyledText {
            id:caption
            anchors.centerIn:parent
            width:Math.min(implicitWidth,Math.max(1,btn.width-12))
            elide:Text.ElideRight
            text:btn.label
            font:Tokens.font.label.large
            color:btn.selected?Colours.palette.onPrimary:Colours.palette.onSurface
        }
        MouseArea {id:tap;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onPressed:root.finishField();onClicked:btn.clicked()}
    }
    component Note: StyledText {
        Layout.fillWidth:true
        wrapMode:Text.WordWrap
        font:Tokens.font.body.medium
        color:Colours.palette.onSurfaceVariant
    }
    component Range: QQC.Slider {
        id:r
        Layout.fillWidth:true
        stepSize:1
        onPressedChanged:if(pressed)root.finishField()
        implicitWidth:180;Layout.minimumWidth:90;implicitHeight:32
        background:Rectangle{
            x:r.leftPadding;y:(r.height-height)/2;width:r.availableWidth;height:5;radius:3
            color:Colours.palette.surfaceContainerHighest
            Rectangle{width:parent.width*r.visualPosition;height:parent.height;radius:3;color:Colours.palette.primary}
        }
        handle:Rectangle{
            width:16;height:16;radius:8;color:Colours.palette.primary
            x:r.leftPadding+r.visualPosition*(r.availableWidth-width);y:(r.height-height)/2
        }
    }
    ColumnLayout {
        anchors.fill:parent;spacing:Tokens.spacing.medium
        RowLayout {
            StyledText {text:"Глубина";font:Tokens.font.title.large;Layout.fillWidth:true}
            IconAction{symbol:"help";hint:"Справка";checked:root.helpOpen;onClicked:root.helpOpen=!root.helpOpen}
            Btn {visible:!root.historyMode;label:root.options.enabled?"Включено":"Выключено";selected:root.options.enabled;Layout.fillWidth:false;onClicked:root.option("enabled",!root.options.enabled)}
        }
        RowLayout {
            Layout.fillWidth:true
            visible:root.advanced||root.helpOpen
            Note {text:root.startedPath.split("/").pop()??"";maximumLineCount:1;wrapMode:Text.NoWrap;elide:Text.ElideMiddle;Layout.minimumWidth:0}
            StyledText {
                visible:!!root.backend
                text:root.backend
                color:Colours.palette.primary
                font:Tokens.font.label.large
            }
        }
        ColumnLayout {
            visible:root.historyMode
            Layout.fillWidth:true;Layout.fillHeight:true
            spacing:10
            RowLayout {
                StyledText{text:"История";font:Tokens.font.title.medium;Layout.fillWidth:true}
                Btn{label:"К редактору";Layout.fillWidth:false;enabled:!root.busy;onClicked:root.leaveHistory(false)}
            }
            Note{visible:root.helpOpen;text:root.live?"Предпросмотр на столе. Нажмите выбранную кнопку ещё раз, чтобы вернуться.":root.versions.length>1?"Выберите А и Б. Двигайте разделитель, приближайте колесом, сдвигайте ПКМ.":"Здесь сохраняются предыдущие маски и их настройки после применения."}
            RowLayout {
                visible:root.total>1 && !root.live && !!root.pair
                enabled:!root.busy
                Btn{label:"‹";Layout.fillWidth:false;enabled:root.compareFrame>0;onClicked:root.historyRequest("compare",root.compareFrame-1)}
                NumberBox{title:"Кадр истории";current:Math.round(historyTime.value)+1;low:1;high:root.total;onEntered:n=>root.historyRequest("compare",n-1)}
                Range{id:historyTime;from:0;to:Math.max(1,root.total-1);onPressedChanged:if(!pressed&&Math.round(value)!==root.compareFrame)root.historyRequest("compare",Math.round(value))}
                Btn{label:"›";Layout.fillWidth:false;enabled:root.compareFrame+1<root.total;onClicked:root.historyRequest("compare",root.compareFrame+1)}
            }

            ColumnLayout {
                visible:root.editingKey!==""
                Layout.fillWidth:true
                Note {visible:root.helpOpen;text:"Название версии · пустое поле вернёт дату"}
                RowLayout {
                    Rectangle {
                        Layout.fillWidth:true;implicitHeight:42;radius:12
                        color:Colours.palette.surfaceContainerHighest
                        border.color:nameField.activeFocus?Colours.palette.primary:Colours.palette.outlineVariant
                        TextInput {
                            id:nameField
                            anchors.fill:parent;anchors.leftMargin:12;anchors.rightMargin:12
                            verticalAlignment:TextInput.AlignVCenter
                            font:Tokens.font.body.medium;color:Colours.palette.onSurface
                            selectionColor:Colours.palette.primary
                            selectedTextColor:Colours.palette.onPrimary
                            maximumLength:60;clip:true;selectByMouse:true
                            onAccepted:root.annotate(root.editingKey,"name",text)
                            Keys.onEscapePressed:root.editingKey=""
                        }
                    }
                    Btn{Layout.fillWidth:false;label:"ОК";selected:true;onClicked:root.annotate(root.editingKey,"name",nameField.text)}
                    IconAction{symbol:"close";hint:"Отменить";onClicked:root.editingKey=""}
                }
            }
            ListView {
                id: versionList
                enabled:!root.editingKey&&!root.busy&&!root.changedPath
                Layout.fillWidth:true;Layout.fillHeight:true
                spacing:6;clip:true
                model:root.versions
                boundsBehavior:Flickable.StopAtBounds
                QQC.ScrollBar.vertical:QQC.ScrollBar{}
                delegate:Rectangle {
                    required property var modelData
                    id:version
                    width:versionList.width-10
                    height:versionBody.implicitHeight+17
                    radius:Tokens.rounding.medium
                    color:modelData.key===root.rightKey?Colours.palette.secondaryContainer:Colours.palette.surfaceContainerHigh
                    RowLayout {
                        id:versionBody
                        anchors.left:parent.left;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;anchors.margins:12
                        spacing:6
                        ColumnLayout {
                            Layout.fillWidth:true;spacing:3
                            StyledText {
                                Layout.fillWidth:true;elide:Text.ElideRight;font:Tokens.font.label.large
                                text:root.title(version.modelData)+(version.modelData.name||version.modelData.kind==="version"?"":"   "+version.modelData.date.slice(-8))
                                color:version.modelData.key===root.rightKey?Colours.palette.onSecondaryContainer:Colours.palette.onSurface
                            }
                            Note{
                                maximumLineCount:1;elide:Text.ElideRight
                                text:{
                                    const v=version.modelData
                                    const prefix=v.name ? (v.kind==="current"?"Текущая":v.kind==="backup"?"Резервная":v.date.slice(0,5)) : (v.options.precise?"SAM 2":"Маска")
                                    return prefix+" · "+v.mb.toFixed(1)+" МБ · "+(v.options.enabled?v.options.strength+"%":"выкл.")
                                }
                            }
                        }
                        IconAction {
                            visible:version.modelData.kind!=="draft"
                            symbol:"edit";hint:"Переименовать"
                            onClicked:root.beginRename(version.modelData)
                        }
                        IconAction {
                            visible:version.modelData.kind!=="draft"
                            symbol:"star";checked:version.modelData.pinned
                            hint:checked?"Открепить":"Закрепить и защитить от очистки"
                            onClicked:root.annotate(version.modelData.key,"pinned",!version.modelData.pinned)
                        }
                        Repeater {
                            model:["А","Б"]
                            delegate:Btn {
                                required property int index
                                required property string modelData
                                label:modelData
                                Layout.fillWidth:false;Layout.preferredWidth:38
                                enabled:!root.busy && !root.changedPath
                                selected:(index?root.rightKey:root.leftKey)===version.modelData.key
                                onClicked:root.choose(version.modelData.key,index===0)
                            }
                        }
                    }
                }
            }
            Note {
                visible:!!root.rightVersion
                text:{
                    const left=root.live&&root.previewLeft
                    const ver=left?root.leftVersion:root.rightVersion
                    const opt=ver?.options
                    if(!opt)return ""
                    const names=root.targetText(opt.targets)+(Object.keys(opt.instances??{}).length?" · По одному: "+Object.keys(opt.instances).length:"")
                    return (left?"А":"Б")+" · "+ver.width+" × "+ver.height+" · Мягкость "+opt.feather+" · Отступ "+opt.margin+"\n"+(names||"Виджеты не выбраны")
                }
                maximumLineCount:3;elide:Text.ElideRight
            }
            RowLayout{
                enabled:!root.busy && !root.changedPath
                visible:!!root.rightVersion
                Btn{visible:root.leftKey!==root.rightKey;label:root.live&&root.previewLeft?"К сравнению":"А на столе";selected:root.live&&root.previewLeft;onClicked:root.liveCompare(true)}
                Btn{label:root.live&&!root.previewLeft?"К сравнению":"Б на столе";selected:root.live&&!root.previewLeft;onClicked:root.liveCompare(false)}
            }
            Note{text:"Доступно "+(root.room/1e9).toFixed(2)+" ГБ · лимит 12 ГБ"+(root.removedCount?" · Удалено: "+root.removedCount:"")}
            Note{visible:root.confirm!=="";text:root.confirm==="forget"?"Удалить версию Б навсегда?":root.dirty||!!root.draft?"Текущая версия останется в истории. Несохранённые правки будут потеряны.":"Версия Б заменит текущую. Текущая останется в истории."}
            RowLayout {
                visible:!root.editingKey && root.confirm==="" && ["backup","version"].includes(root.rightVersion?.kind)
                Btn{visible:root.rightVersion?.kind==="version"&&!root.rightVersion?.pinned;label:"Удалить Б";enabled:!root.busy&&!root.changedPath;onClicked:root.confirm="forget"}
                Btn{label:"Восстановить Б";selected:true;enabled:!root.busy&&!root.changedPath;onClicked:root.confirm="restore"}
            }
            RowLayout {
                visible:root.confirm!==""
                enabled:!root.busy && !root.changedPath
                Btn{label:"Отмена";onClicked:root.confirm=""}
                Btn{label:root.confirm==="forget"?"Да, удалить":"Восстановить";selected:true;onClicked:{root.live=false;root.historyRequest(root.confirm)}}
            }
        }
        RowLayout {
            visible:!root.historyMode
            Btn{label:"Простой";selected:!root.advanced;onClicked:root.switchMode(false)}
            Btn{label:"Расширенный";selected:root.advanced;onClicked:root.switchMode(true)}
        }
        RowLayout {
            visible:!root.historyMode
            spacing:3
            enabled:!root.busy&&!root.failed&&!root.changedPath
            Repeater {
                model:[["select_all","Маска"],["tune","Эффекты"],["widgets","Виджеты"],["layers","Слои"],["history","История"]]
                delegate:Rectangle {
                    id:tab
                    required property var modelData
                    required property int index
                    readonly property bool current:index===(!root.live?0:root.fxMode?1:root.mediaMode?3:2)
                    Layout.fillWidth:true;Layout.preferredWidth:1;implicitHeight:60;radius:9
                    enabled:index===0||index===4||(index===3?!root.dirty&&!root.marks.length:root.canPreview)
                    color:current?Colours.palette.primary:tabMouse.containsMouse?Colours.palette.secondaryContainer:"transparent"
                    opacity:enabled?1:.45
                    activeFocusOnTab:true;Accessible.name:modelData[1];Accessible.role:Accessible.Button
                    Keys.onReturnPressed:root.openTab(index)
                    border.width:activeFocus?1:0;border.color:Colours.palette.onSurface
                    Column {
                        anchors.centerIn:parent;spacing:2
                        MaterialIcon{anchors.horizontalCenter:parent.horizontalCenter;text:tab.modelData[0];fontStyle:Tokens.font.icon.large;color:tab.current?Colours.palette.onPrimary:Colours.palette.onSurface}
                        StyledText{anchors.horizontalCenter:parent.horizontalCenter;text:tab.modelData[1];font:Tokens.font.label.small;color:tab.current?Colours.palette.onPrimary:Colours.palette.onSurface}
                    }
                    MouseArea{id:tabMouse;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:root.openTab(tab.index)}
                }
            }
        }
        RowLayout{
            visible:root.advanced&&root.live&&(root.fxMode||root.mediaMode)&&!root.historyMode
            Btn{label:root.trackVisible?"Свернуть шкалу":"Таймлайн";selected:root.trackVisible;onClicked:root.toggleTrack()}
            StyledText{visible:root.trackVisible;text:DepthMotion.labels[root.channel]+" · "+root.keys.length;font:Tokens.font.label.large}

        }
        Note{visible:root.helpOpen&&root.trackVisible;text:"Ромб у параметра добавляет ключ только на его дорожку. Двойной щелчок на шкале ставит ключ. «Кривая» меняет переход до следующего ключа."}
        Flickable {
            id:toolsScroll
            visible:!root.historyMode
            Layout.fillWidth:true;Layout.fillHeight:true
            contentHeight:tools.implicitHeight;clip:true;boundsBehavior:Flickable.StopAtBounds
            QQC.ScrollBar.vertical:QQC.ScrollBar{}
            ColumnLayout {
                id:tools;width:parent.width-10;spacing:10
                enabled:!root.busy&&!root.failed&&!root.changedPath
                ColumnLayout {
                    visible:root.live&&root.fxMode
                    spacing:10
                    RowLayout{
                        IconAction{symbol:"arrow_back";hint:"К списку слоёв";onClicked:root.openTab(3)}
                        StyledText{text:root.layerName(root.layerIndex);font:Tokens.font.title.medium;elide:Text.ElideMiddle;Layout.minimumWidth:0;Layout.fillWidth:true}
                        Btn{
                            visible:mixer.chosen(root.fx).length>0||Object.keys(root.fx.manual??{}).length>0||!!root.fx.enabled
                            Layout.fillWidth:false
                            readonly property bool showing:!!root.fx.enabled&&!!root.options.enabled&&!root.mediaItem?.hidden
                            label:showing?"Скрыть эффекты":"Показать эффекты"
                            selected:showing
                            onClicked:root.setFx("enabled",!showing)
                        }
                        IconAction{visible:root.advanced;symbol:"restart_alt";hint:"Сбросить эффекты слоя";onClicked:root.writeFx({})}
                    }
                    RowLayout{
                        Repeater{
                            model:["Стили","Настройка","Цвет"]
                            delegate:Btn{
                                required property int index
                                required property string modelData
                                objectName:"fxTab_"+index
                                selected:root.fxPanel===index;label:modelData
                                onClicked:{root.fxPanel=index;root.picking=false;toolsScroll.contentY=0}
                            }
                        }
                    }
                    Note{visible:root.helpOpen&&!root.advanced;text:"Стили можно совмещать. Изменения действуют на весь ролик. Для параметра с отдельной дорожкой нажмите «Изменить анимацию»."}
                    Note{visible:root.helpOpen&&root.advanced;text:"Стили можно совмещать. В «Настройке» ползунки меняют параметры только выбранного слоя. В «Цвете» задаётся оттенок контура и свечения."}
                    ColumnLayout{
                        visible:root.fxPanel===0
                        Repeater {
                            model:mixer.presets
                            delegate:Rectangle{
                                id:styleRow
                                required property var modelData
                                readonly property bool chosen:!!root.fx.enabled&&!!root.options.enabled&&!root.mediaItem?.hidden&&mixer.chosen(root.fx).includes(modelData[0])
                                Layout.fillWidth:true;implicitHeight:46;radius:8
                                color:chosen?Colours.palette.secondaryContainer:Colours.palette.surfaceContainerHigh
                                border.width:activeFocus?1:0
                                border.color:Colours.palette.primary
                                RowLayout{
                                    anchors.fill:parent;anchors.margins:9
                                    MaterialIcon{text:styleRow.chosen?"check_box":"check_box_outline_blank";color:styleRow.chosen?Colours.palette.onSecondaryContainer:Colours.palette.onSurfaceVariant}
                                    StyledText{text:styleRow.modelData[0];font:Tokens.font.label.large;color:styleRow.chosen?Colours.palette.onSecondaryContainer:Colours.palette.onSurface;Layout.fillWidth:true}
                                }
                                activeFocusOnTab:true
                                Accessible.name:modelData[0];Accessible.role:Accessible.CheckBox;Accessible.checked:chosen
                                Keys.onSpacePressed:root.togglePreset(modelData[0])
                                MouseArea{anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onPressed:root.finishField();onClicked:root.togglePreset(styleRow.modelData[0])}
                            }
                        }
                    }
                    Btn{
                        visible:root.fxPanel===2&&!root.advanced&&!!root.lanes["fx.color"]
                        label:"Изменить анимацию цвета"
                        onClicked:root.openAnimatedFx("fx.color")
                    }
                    ColumnLayout {
                        visible:root.fxPanel===2&&(root.advanced||!root.lanes["fx.color"])
                        RowLayout {
                            Btn{label:"Акцент оболочки";selected:root.accent;onClicked:root.setFx("colorMode","accent")}
                            Btn{label:"Свой цвет";selected:!root.accent;onClicked:root.setFx("color",root.fx.color??root.ink.toString())}
                        }
                        Rectangle{visible:root.accent;Layout.fillWidth:true;implicitHeight:40;radius:7;color:Colours.palette.primary
                            StyledText{anchors.centerIn:parent;text:root.ink.toString().toUpperCase();color:Colours.palette.onPrimary;font:Tokens.font.label.large}
                        }
                        RowLayout{visible:root.trackVisible;LaneButton{laneId:"fx.color"} Note{text:"Цвет эффекта"}}
                        DepthColor{visible:!root.accent;editor:root;current:root.ink;onChanged:hex=>root.setFx("color",hex)}
                        Btn{label:root.picking?"Отменить выбор":"Пипетка с обоев";selected:root.picking;onClicked:root.picking=!root.picking}
                    }
                    ColumnLayout {
                        visible:root.fxPanel===1
                        GridLayout{
                            columns:2
                            Repeater{
                                model:["Контур и свет","Тень","Коррекция","Анимация"]
                                delegate:Btn{
                                    required property int index
                                    required property string modelData
                                    selected:root.fxGroup===index;label:modelData;onClicked:root.fxGroup=index
                                }
                            }
                        }
                        GridLayout{
                            visible:root.fxGroup>=2
                            columns:2
                            Repeater{
                                model:root.fxGroup===2?["Без фильтров","Чёрно-белый","Сепия","Два тона","Постер","Негатив","Лёд","Кино"]:["Без движения","Пульс","Перелив","Блик","Строки ТВ","Смена тона"]
                                delegate:Btn{
                                    required property int index
                                    required property string modelData
                                    readonly property string field:root.fxGroup===2?"look":"motion"
                                    readonly property int bits:mixer.bits(root.fx,field)
                                    selected:index===0?bits===0:!!(bits&(1<<(index-1)))
                                    label:modelData
                                    onClicked:{
                                        if(field==="motion"&&index===1&&!root.fx.glow&&!root.fx.outline&&!root.fx.rim)root.setFx("glow",70)
                                        if(field==="motion"&&index===2&&!root.fx.glow&&!root.fx.outline&&!root.fx.rim)root.setFx("outline",3)
                                        root.setFx(field,index)
                                    }
                                }
                            }
                        }
                        Repeater{
                        model:[
                            [["outline","Обводка",0,12,0],["opacity","Плотность",0,100,100],["glow","Свечение",0,100,0],["rim","Свет внутри",0,100,0],["radius","Радиус",2,60,18]],
                            [["shadow","Плотность",0,100,0],["blur","Размытие",0,60,12],["dx","По горизонтали",-80,80,8],["dy","По вертикали",-80,80,12]],
                            [["mix","Сила фильтра",0,100,100],["light","Яркость",-65,65,0],["contrast","Контраст",0,200,100],["saturation","Насыщенность",0,220,100],["warmth","Теплота",-100,100,0],["hue","Оттенок",-180,180,0]],
                            [["speed","Скорость",0.25,4,1],["amount","Интенсивность",0,100,50]]
                        ][root.fxGroup]

                            delegate:Param{
                                required property var modelData
                                readonly property string key:modelData[0]
                                visible:key==="opacity"?!!root.fx.outline:key==="mix"?!!mixer.bits(root.fx,"look"):key==="amount"?mixer.bits(root.fx,"motion")>=4:key==="speed"?!!mixer.bits(root.fx,"motion"):true
                                laneId:"fx."+key;label:modelData[1];current:root.fx[key]??modelData[4]
                                low:modelData[2];high:modelData[3];step:key==="speed"?.25:1
                                onEdited:n=>root.setFx(key,n)
                            }
                        }
                        Btn{label:"Вернуть параметры стилей";visible:Object.keys(root.fx.manual??{}).length>0;onClicked:root.resetStyleParams()}
                    }
                }
                ColumnLayout {
                    visible:root.live&&root.mediaMode
                    spacing:8
                    RowLayout{
                        StyledText{text:"Слои";font:Tokens.font.title.medium;Layout.fillWidth:true}
                        Btn{Layout.fillWidth:false;label:picker.running?"Выбор…":"+  Добавить файлы";enabled:!picker.running;selected:true;onClicked:picker.running=true}
                    }
                    Note{visible:root.helpOpen;text:"Верхние слои ближе к вам. Стрелками можно перенести слой через персонажа. Файлы остаются по исходным путям."}
                    ColumnLayout{
                        spacing:3
                        Repeater{
                            model:root.stackOrder.length
                            delegate:Rectangle{
                                id:row
                                required property int index
                                readonly property int idx:root.stackOrder[index]??-1
                                readonly property var itemData:root.layers[idx]
                                readonly property bool chosen:root.layerIndex===idx
                                Layout.fillWidth:true;implicitHeight:48;radius:7
                                color:chosen?Colours.palette.secondaryContainer:Colours.palette.surfaceContainerHigh
                                border.width:root.dropIndex===index?2:0
                                border.color:Colours.palette.primary
                                RowLayout{
                                    anchors.fill:parent;anchors.leftMargin:6;anchors.rightMargin:6;spacing:6
                                    IconAction{
                                        symbol:row.idx<0?"person":row.itemData?.hidden?"visibility_off":"visibility"
                                        hint:row.idx<0?"Персонаж":"Показать или скрыть"
                                        onClicked:{if(row.idx<0)root.selectLayer(-1);else root.changeLayer(row.idx,{hidden:!row.itemData.hidden})}
                                    }
                                    Item {
                                        Layout.fillWidth:true;Layout.fillHeight:true
                                        StyledText{
                                            anchors.fill:parent;verticalAlignment:Text.AlignVCenter
                                            text:root.layerName(row.idx)
                                            font:Tokens.font.label.large;elide:Text.ElideMiddle
                                            color:row.chosen?Colours.palette.onSecondaryContainer:Colours.palette.onSurface
                                            opacity:row.itemData?.hidden ? .48 : 1
                                        }
                                        MouseArea{anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:root.selectLayer(row.idx)}
                                    }
                                    Item {
                                        Layout.preferredWidth:36;Layout.fillHeight:true
                                        MaterialIcon{anchors.centerIn:parent;text:"drag_indicator";color:Colours.palette.onSurfaceVariant}
                                        MouseArea{
                                            id:grip;anchors.fill:parent;preventStealing:true
                                            cursorShape:pressed?Qt.ClosedHandCursor:Qt.OpenHandCursor
                                            property real startY
                                            onPressed:m=>{root.selectLayer(row.idx);startY=m.y;root.dropIndex=row.index}
                                            onPositionChanged:m=>{if(pressed)root.dropIndex=Math.max(0,Math.min(root.layers.length,row.index+Math.round((m.y-startY)/(row.height+3))))}
                                            onReleased:{const step=root.dropIndex-row.index;root.dropIndex=-1;if(step)root.moveLayer(step)}
                                            onCanceled:root.dropIndex=-1
                                        }
                                    }
                                    IconAction{symbol:"tune";hint:"Эффекты слоя";checked:!!(row.idx<0?root.options.fx:row.itemData?.fx)?.enabled;onClicked:{root.selectLayer(row.idx);root.openTab(1)}}
                                }
                            }
                        }
                    }
                    RowLayout{
                        IconAction{symbol:"arrow_upward";hint:"Выше";enabled:root.stackOrder.indexOf(root.layerIndex)>0;opacity:enabled?1:.3;onClicked:root.moveLayer(-1)}
                        IconAction{symbol:"arrow_downward";hint:"Ниже";enabled:root.stackOrder.indexOf(root.layerIndex)<root.layers.length;opacity:enabled?1:.3;onClicked:root.moveLayer(1)}
                        IconAction{visible:!!root.mediaItem;symbol:"content_copy";hint:"Создать копию";onClicked:root.cloneLayer()}
                        IconAction{visible:!!root.mediaItem;symbol:"delete";hint:"Удалить слой";onClicked:root.deleteLayer()}
                        Btn{visible:root.confirmRemove;label:"Удалить?";onClicked:root.deleteLayer()}
                        Btn{label:"Эффекты слоя";enabled:root.layerIndex>=0||root.subject;onClicked:root.openTab(1)}
                    }
                    ColumnLayout{
                        visible:!!root.mediaItem
                        spacing:8
                        Rectangle{
                            Layout.fillWidth:true;implicitHeight:36;radius:7;color:Colours.palette.surfaceContainerHighest
                            TextInput{
                                id:layerTitle
                                property string savedText:original
                                anchors.fill:parent;anchors.leftMargin:9;anchors.rightMargin:9;verticalAlignment:TextInput.AlignVCenter
                                font:Tokens.font.body.medium;color:Colours.palette.onSurface
                                maximumLength:96;selectByMouse:true;clip:true
                                property string original:root.layerName(root.layerIndex)
                                onOriginalChanged:if(!activeFocus)text=original
                                Component.onCompleted:text=original
                                onActiveFocusChanged:{
                                    if(activeFocus){root.focusField=layerTitle;selectAll()}
                                    else{
                                        if(root.focusField===layerTitle)root.focusField=null
                                        if(text.trim()!==original&&root.mediaItem)root.patchLayer("name",text.trim())
                                        text=original
                                    }
                                }
                                onAccepted:focus=false
                                Keys.onEscapePressed:{text=original;focus=false}
                            }
                        }
                        Btn{visible:root.motionLocked;label:"Изменить анимацию";onClicked:root.switchMode(true)}
                        Param{laneId:"size";enabled:root.advanced||!root.lanes.size;label:"Размер, %";low:3;high:100;current:Math.round((root.mediaItem?.size??.23)*100);onEdited:n=>root.patchLayer("size",n/100)}
                        Param{laneId:"angle";enabled:root.advanced||!root.lanes.angle;label:"Поворот, °";low:-3600;high:3600;sliderLow:-360;sliderHigh:360;current:Math.round(root.mediaItem?.angle??0);onEdited:n=>root.patchLayer("angle",n)}
                        Param{laneId:"opacity";enabled:root.advanced||!root.lanes.opacity;label:"Непрозрачность";low:0;high:100;current:Math.round((root.mediaItem?.opacity??1)*100);onEdited:n=>root.patchLayer("opacity",n/100)}
                        RowLayout{
                            visible:root.advanced
                            LaneButton{laneId:"position"}
                            Note{text:"X, %"}
                            NumberBox{title:"X";current:Math.round((root.mediaItem?.cx??.5)*1000)/10;low:0;high:100;step:.1;onEntered:n=>root.patchLayer("cx",n/100)}
                            Note{text:"Y, %"}
                            NumberBox{title:"Y";current:Math.round((root.mediaItem?.cy??.5)*1000)/10;low:0;high:100;step:.1;onEntered:n=>root.patchLayer("cy",n/100)}
                            Btn{label:"По центру";onClicked:root.changeLayer(root.layerIndex,{cx:.5,cy:.5})}
                        }
                        Btn{visible:root.advanced&&root.total>1;label:(root.timing?"▾  ":"▸  ")+"Кадры  "+((root.mediaItem?.start??0)+1)+" – "+((root.mediaItem?.end??0)+1);onClicked:{root.timing=!root.timing;root.playInterval=false}}
                        ColumnLayout{
                            visible:root.advanced&&root.total>1&&root.timing
                            Param{label:"С кадра";low:1;high:root.total;current:(root.mediaItem?.start??0)+1;onEdited:n=>root.patchLayer("start",Math.min(n-1,root.mediaItem.end))}
                            Param{label:"По кадр";low:1;high:root.total;current:(root.mediaItem?.end??0)+1;onEdited:n=>root.patchLayer("end",Math.max(n-1,root.mediaItem.start))}
                            RowLayout{
                                Btn{label:"Этот кадр";onClicked:root.changeLayer(root.layerIndex,{start:root.trackVisible?root.playhead:root.frame,end:root.trackVisible?root.playhead:root.frame})}
                                Btn{label:"Весь ролик";onClicked:root.changeLayer(root.layerIndex,{start:0,end:root.total-1})}
                            }
                            Btn{label:root.playInterval?"К размещению":"Проверить интервал";selected:root.playInterval;onClicked:root.playInterval=!root.playInterval}
                        }
                    }
                }
                ColumnLayout {
                    visible:!root.live;spacing:8
                    StyledText{text:root.toolbox.find(t=>t[0]===root.tool)?.[2]??"";font:Tokens.font.title.medium}
                    Note{visible:root.helpOpen;text:root.tool==="lasso"?"Обведите деталь с небольшим запасом. Лассо сравнит цвета по обе стороны контура.":root.colorTool?"Начните на нужном цвете. Чем выше допуск, тем больше близких оттенков попадёт в выделение. Для удаления светлого фона выберите «Вычесть» и нажмите на фон.":root.modelAvailable?"Рамка и точки задают объект для SAM 2. Карандаш и ластик меняют все пиксели под мазком.":"Карандаш и ластик меняют все пиксели под мазком."}
                    RowLayout {
                        visible:root.existing||!!root.draft
                        Btn{label:"Деталь";selected:root.detailMode;enabled:!root.dirty;onClicked:root.editDetail(true)}
                        Btn{label:"Весь объект";selected:!root.detailMode;enabled:!root.marks.length;onClicked:root.editDetail(false)}
                    }
                    RowLayout {
                        visible:root.colorTool
                        Note{text:"Допуск";Layout.preferredWidth:131;Layout.fillWidth:false}
                        Range{from:1;to:80;value:root.tolerance;onPressedChanged:if(!pressed)root.adjustTolerance(value);onMoved:root.tolerance=Math.round(value)}
                        NumberBox{title:"Допуск";current:root.tolerance;low:1;high:80;onEntered:n=>root.adjustTolerance(n)}
                    }
                    RowLayout{
                        visible:root.tool==="smart"||root.tool==="paint"||root.tool==="erase"
                        Note{text:"Кисть, px";Layout.fillWidth:false;Layout.preferredWidth:90;wrapMode:Text.NoWrap}
                        Range{from:1;to:121;stepSize:2;value:root.diameter;onMoved:root.diameter=1+2*Math.round((value-1)/2)}
                        NumberBox{title:"Кисть";current:root.diameter;low:1;high:121;step:2;onEntered:n=>root.diameter=n}
                        Btn{label:"1 px";selected:root.diameter===1;Layout.fillWidth:false;onClicked:root.diameter=1}
                    }
                    RowLayout {
                        visible:root.modelAvailable&&!root.detailMode&&root.prompts.length===1 && root.prompts[0]?.tool==="add"
                        Repeater {
                            model:["Целиком","Часть","Деталь"]
                            delegate:Btn {
                                required property int index
                                required property string modelData
                                selected:(root.prompts[0]?.variant??0)===index
                                label:modelData
                                onClicked:root.variant(index)
                            }
                        }
                    }
                    ColumnLayout {
                        visible:root.detailMode
                        Btn{visible:(root.tool==="smart"||root.tool==="lasso")&&!root.removeDetail;label:root.clean?"✓  Убирать фон":"Убирать фон";selected:root.clean;onClicked:{root.clean=!root.clean;if(root.marks.length)root.send("show")}}
                        Note{visible:root.helpOpen;text:"Локальная правка следует за движением детали. Очистка снимает старое выделение с пикселей другого цвета внутри мазка."}
                        RowLayout {
                            Btn{label:"Добавить";selected:!root.removeDetail;onClicked:{root.removeDetail=false;root.send("show")}}
                            Btn{label:"Вычесть";selected:root.removeDetail;onClicked:{root.removeDetail=true;root.send("show")}}
                        }
                        StyledText{visible:root.total>1;text:"Перенос правки";font:Tokens.font.title.medium;Layout.topMargin:12}
                        GridLayout {
                            columns:2
                            visible:root.total>1
                            Btn{label:"1 кадр";selected:root.reach===0;onClicked:root.reach=0}
                            Btn{label:"± 15 кадров";selected:root.reach===15;onClicked:root.reach=15}
                            Btn{label:"До опорных";selected:root.reach===-1;onClicked:root.reach=-1}
                            Btn{label:"Весь ролик";selected:root.reach===root.total;onClicked:root.reach=root.total}
                        }

                    }
                    ColumnLayout {
                    visible:!root.detailMode
                    Btn{visible:root.total>1;enabled:root.existing||!!root.draft||root.actions.some(a=>!a.single);label:root.single?"Только этот кадр":"До соседних опорных кадров";selected:root.single;onClicked:root.single=!root.single}
                    RowLayout {
                        visible:root.modelAvailable&&root.total>1&&(!root.canRebuild||root.fullRebuild)
                        Btn{label:"Быстро · CPU";selected:!root.options.precise;onClicked:{root.live=false;root.option("precise",false)}}
                        Btn{label:"SAM 2";selected:!!root.options.precise;onClicked:root.option("precise",true)}
                    }

                    }
                }
                ColumnLayout{
                    visible:!root.live
                    StyledText{text:"Просмотр";font:Tokens.font.title.medium;Layout.topMargin:12}
                    RowLayout{
                        Btn{label:"Исходник";selected:!root.cut&&!root.showMask;onClicked:{if(root.cut)root.showCut(false);root.showMask=false}}
                        Btn{label:"Маска";selected:!root.cut&&root.showMask;onClicked:root.showCut(false)}
                        Btn{label:"Вырез";selected:root.cut;onClicked:root.showCut(true)}
                    }
                    RowLayout{
                        visible:!root.cut&&root.showMask
                        Note{text:"Подсветка";Layout.preferredWidth:131;Layout.fillWidth:false}
                        Range{from:10;to:95;value:root.overlayOpacity*100;onMoved:root.overlayOpacity=value/100}
                        NumberBox{title:"Подсветка";current:Math.round(root.overlayOpacity*100);low:10;high:95;onEntered:n=>root.overlayOpacity=n/100}
                    }
                    Note{text:base.sourceSize.width+" × "+base.sourceSize.height+"  ·  Опорные кадры  "+root.actions.filter(a=>!a.single).map(a=>a.i+1).filter((v,i,arr)=>arr.indexOf(v)===i).length}
                }
                Btn{visible:root.missed.length>0;label:"Проверить пропуски ("+root.missed.length+")";enabled:!root.marks.length;onClicked:{root.live=false;root.send("show",(root.missed.find(i=>i>root.frame+1)??root.missed[0])-1)}}
                ColumnLayout {
                visible:root.live&&!root.fxMode&&!root.mediaMode
                RowLayout {
                    Btn{label:"По типу";selected:!root.byCard;onClicked:root.byCard=false}
                    Btn{label:"По одному";selected:root.byCard;enabled:root.cards.length>0;onClicked:root.selectCard(root.cardKey)}
                }
                ColumnLayout {
                    visible:root.byCard && !!root.selectedCard
                    spacing:8
                    Note{visible:root.helpOpen;text:"Выберите карточку на столе или в списке. Точка отмечает личные настройки."}
                    Flow {
                        id:cardChoices
                        Layout.fillWidth:true;spacing:5
                        Repeater {
                            model:root.cards
                            delegate:Btn {
                                required property var modelData
                                width:Math.min(implicitWidth,cardChoices.width)
                                label:(root.options.instances?.[modelData.key]?"• ":"")+modelData.name
                                selected:root.selectedCard?.key===modelData.key
                                onClicked:root.selectCard(modelData.key)
                            }
                        }
                    }
                    RowLayout{
                        Btn{label:"За объектом";selected:root.behind;onClicked:root.tune("enabled",true)}
                        Btn{label:"Поверх";selected:!root.behind;onClicked:root.tune("enabled",false)}
                    }
                    Btn{label:"Вернуть настройки типа";enabled:!!root.localStyle;onClicked:root.tune("reset",null)}
                }
                ColumnLayout {
                    visible:!root.byCard
                    spacing:8
                    Note {visible:root.helpOpen&&Object.keys(root.options.instances??{}).length>0;text:"Отдельные настройки карточек важнее настроек типа."}
                RowLayout {
                    StyledText{text:"За объектом";font:Tokens.font.title.medium;Layout.fillWidth:true}
                    Btn {
                        label:"Все";Layout.fillWidth:false
                        selected:root.options.targets.includes("*")&&!root.options.targets.some(k=>k.startsWith("!"))
                        onClicked:root.option("targets",["*"].concat(root.options.targets.filter(k=>root.extraIds.includes(k))))
                    }
                    Btn {
                        label:"Снять";Layout.fillWidth:false
                        onClicked:root.option("targets",root.options.targets.filter(k=>root.extraIds.includes(k)))
                    }
                }
                Flow{
                    id:targetFlow
                    Layout.fillWidth:true;spacing:6
                    Repeater{
                        model:root.entireCatalog?root.widgetIds:root.activeIds
                        delegate:Btn{
                            required property string modelData
                            label:root.widgetName(modelData)
                            width:Math.min(implicitWidth,targetFlow.width)
                            selected:root.selectedTarget(modelData)
                            onClicked:root.toggleTarget(modelData)
                        }
                    }
                }
                Btn {
                    label:root.entireCatalog?"Свернуть каталог":"Каталог виджетов ("+root.widgetIds.length+")"
                    onClicked:root.entireCatalog=!root.entireCatalog
                }
                ColumnLayout {
                    visible:root.entireCatalog
                    Note{text:"Другие слои рабочего стола"}
                    Flow {
                        Layout.fillWidth:true;spacing:6
                        Repeater {
                            model:root.extraIds
                            delegate:Btn {
                                required property string modelData
                                label:root.widgetName(modelData)
                                selected:root.selectedTarget(modelData)
                                onClicked:root.toggleTarget(modelData)
                            }
                        }
                    }
                }
                }
                Repeater{
                    model:[["strength","Сила",0,100],["feather","Мягкость",0,6],["margin","Отступ",-5,5]]
                    delegate:RowLayout{
                        required property var modelData
                        enabled:!root.selectedCard || root.behind
                        opacity:enabled?1:.45
                        Note{text:modelData[1];Layout.fillWidth:false;Layout.preferredWidth:108}
                        Range{from:modelData[2];to:modelData[3];value:root.localStyle?.[modelData[0]]??root.options[modelData[0]];onMoved:root.selectedCard?root.tune(modelData[0],Math.round(value)):root.option(modelData[0],Math.round(value))}
                        NumberBox{title:modelData[1];low:modelData[2];high:modelData[3];current:root.localStyle?.[modelData[0]]??root.options[modelData[0]];onEntered:n=>root.selectedCard?root.tune(modelData[0],n):root.option(modelData[0],n)}
                    }
                }
                }
                Btn {visible:root.live&&!root.fxMode&&!root.mediaMode&&root.existing;label:root.confirmDelete?"Снять и оставить в истории?":"Снять маску";onClicked:{if(root.confirmDelete)root.send("delete");else root.confirmDelete=true}}
            }
        }
        RowLayout{
            visible:!!root.draft&&!root.historyMode&&!root.busy&&!root.dirty&&!root.marks.length
            Note{text:root.confirmDiscard?"Удалить черновик?":root.status==="Черновик восстановлен"?root.status:"Черновик сохранён"}
            Btn{visible:root.confirmDiscard;Layout.fillWidth:false;label:"Отмена";onClicked:root.confirmDiscard=false}
            Btn{Layout.fillWidth:false;label:root.confirmDiscard?"Удалить":"Сбросить";onClicked:{
                if(root.confirmDiscard)root.send("reset")
                else root.confirmDiscard=true
            }}
        }
        RowLayout{
            visible:!root.live&&!root.historyMode&&root.total>1&&!root.busy&&(root.canRebuild||root.detailMode)
            Check{
                visible:root.canRebuild&&!root.detailMode
                label:"Пересчитать всё";checked:root.fullRebuild
                onClicked:root.rebuild(!root.fullRebuild)
            }
            Check{
                visible:!root.fullRebuild&&(root.detailMode?root.reach!==0:!root.single)
                label:"На месте";checked:root.fixedPatch
                onClicked:root.fixedPatch=!root.fixedPatch
            }
        }
        Note{visible:(root.fullRebuild||root.helpOpen)&&!root.live&&!root.historyMode&&(root.existing||!!root.draft)
            text:root.fullRebuild?"Маска строится заново по опорным кадрам. Отдельно перенесённые детали придётся добавить снова.":"По умолчанию переносится только правка. «На месте» оставляет её в тех же координатах во всех выбранных кадрах."}
        Note {visible:text!=="";text:root.changedPath?"Обои сменились. Откройте страницу заново.":(["Черновик сохранён","Черновик восстановлен"].includes(root.status)?"":root.status)+(root.busy&&root.progress?"  "+root.progress+" / "+root.total:"")}
        RowLayout{
            Btn{label:root.busy?"Прервать":"Закрыть";onClicked:{worker.running=false;root.host.showPage("")}}
            Btn{
                visible:!root.historyMode
                label:root.marks.length?(root.total===1||root.reach===0?"Обновить кадр":root.useFixed?"Перенести на месте":"Перенести деталь"):root.dirty?(root.total===1?"Подготовить маску":root.fullRebuild?"Пересчитать маску":root.useFixed?"Перенести правку":"Проследить движение"):"Применить"
                selected:true
                enabled:!picker.running&&(root.canPreview||root.dirty||root.marks.length>0)&&!root.busy&&!root.changedPath&&!root.failed
                onClicked:{
                    root.finishField()
                    if(root.marks.length){root.option("enabled",true);root.send("follow")}
                    else if(root.dirty){root.option("enabled",true);root.send("build")}
                    else root.send("save")
                }
            }
        }
    }
}
