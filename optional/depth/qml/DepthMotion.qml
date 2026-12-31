pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Caelestia.Scheme
import qs.services

Singleton {
    readonly property var neutral:({outline:0,opacity:100,glow:0,rim:0,radius:18,shadow:0,dx:8,dy:12,blur:12,
        light:0,contrast:100,saturation:100,warmth:0,hue:0,mix:100,speed:1,amount:50})
    readonly property var transform:({cx:.5,cy:.5,size:.23,opacity:1,angle:0})
    readonly property var modes:["Плавно","Линейно","Разгон","Замедление","Ступень"]
    readonly property var labels:({all:"Весь слой",position:"Положение",size:"Размер",angle:"Поворот",opacity:"Непрозрачность",fx:"Эффекты",
        "fx.outline":"Обводка","fx.opacity":"Плотность обводки","fx.glow":"Свечение","fx.rim":"Свет внутри","fx.radius":"Радиус",
        "fx.shadow":"Тень","fx.dx":"Сдвиг тени X","fx.dy":"Сдвиг тени Y","fx.blur":"Размытие",
        "fx.light":"Яркость","fx.contrast":"Контраст","fx.saturation":"Насыщенность","fx.warmth":"Теплота","fx.hue":"Оттенок",
        "fx.mix":"Сила фильтра","fx.amount":"Интенсивность","fx.speed":"Скорость","fx.color":"Цвет"})
    readonly property var basic:["position","size","angle","opacity","fx"]
    readonly property var handles:[[1/3,0,2/3,1],[1/3,1/3,2/3,2/3],[1/3,0,2/3,1/3],[1/3,2/3,2/3,1],[.33,0,.67,1]]
    function axis(t,a,b){return t*(3*a*(1-t)*(1-t)+3*b*t*(1-t)+t*t)}
    function inverse(u,c){
        if(u<=0||u>=1)return u
        let l=0,h=1
        for(let i=0;i<20;i++){
            const mid=(l+h)*.5
            if(axis(mid,c[0],c[2])<u)l=mid
            else h=mid
        }
        return (l+h)*.5
    }
    function curve(u,mode){
        if(mode?.length===4)return axis(inverse(u,mode),mode[1],mode[3])
        switch(mode){
        case 1:return u
        case 2:return u*u
        case 3:return u*(2-u)
        case 4:return 0
        default:return u*u*(3-2*u)
        }
    }
    // Integral of each easing curve. Integrating speed avoids jumps when
    // changing it mid-cycle. Whole periods keep the loop seam continuous.
    function primitive(u,mode){
        if(mode?.length===4){
            // Integral y(t) x'(t) dt for a cubic Bezier speed envelope.
            const t=inverse(u,mode)
            const x=[3*mode[0],6*mode[2]-12*mode[0],3+9*(mode[0]-mode[2])]
            const y=[3*mode[1],3*mode[3]-6*mode[1],1+3*(mode[1]-mode[3])]
            let result=0
            for(let i=0;i<3;i++)for(let j=0;j<3;j++)
                result+=x[i]*y[j]*Math.pow(t,i+j+2)/(i+j+2)
            return result
        }
        switch(mode){
        case 1:return u*u/2
        case 2:return u*u*u/3
        case 3:return u*u-u*u*u/3
        case 4:return 0
        default:return u*u*u*(1-u/2)
        }
    }
    function clock(track,count,seconds){
        const source=track?.lanes?.["fx.speed"]??track?.lanes?.fx??track
        const list=source?.keys
        if(!list?.length)return {parts:[{at:0,len:count,v:1,delta:0,mode:0,sum:0}],factor:Math.max(1,Math.round(seconds*(track?.fx?.speed??track?.speed??1)/6))*2*Math.PI/count}
        const parts=[]
        let sum=0
        for(let i=0;i<list.length;i++){
            const a=list[i],b=list[(i+1)%list.length]
            const at=a.at,len=b.at-at+(i===list.length-1?count:0)
            const v=typeof a.v==="number"?a.v:(a.v?.speed??a.pose?.fx?.speed??1)
            const delta=((typeof b.v==="number"?b.v:(b.v?.speed??b.pose?.fx?.speed??1))-v)
            const mode=i===list.length-1&&source.cycle===false?4:a.ease
            parts.push({at,len,v,delta,mode,sum})
            sum+=len*(v+delta*primitive(1,mode))
        }
        return {parts,factor:Math.max(1,Math.round(seconds*sum/count/6))*Math.PI*2/Math.max(.001,sum)}
    }
    function phase(plan,at,count){
        if(!plan)return 0
        const parts=plan.parts
        if(at<parts[0].at)at+=count
        let l=0,h=parts.length
        while(l<h){
            const m=(l+h)>>1
            if(parts[m].at<=at)l=m+1
            else h=m
        }
        const seg=parts[l-1],dt=at-seg.at
        return plan.factor*(seg.sum+dt*seg.v+seg.len*seg.delta*primitive(dt/Math.max(1,seg.len),seg.mode))
    }
    function tint(f){return f.colorMode==="accent"||!f.color?Colours.palette.primary:Qt.tint(f.color,"transparent")}
    function bits(f,k){return f.enabled?(f[k+"Bits"]??(f[k]?1<<(f[k]-1):0)):0}
    function blendFx(left,right,t){
        const a=left??{},b=right??{}
        if(t===0||(!a.enabled&&!b.enabled))return a
        if(a===b)return a
        const base=t<.5?a:b
        const f=Object.assign({},base,{enabled:true})
        for(const k in neutral){
            const x=a.enabled?(a[k]??neutral[k]):neutral[k]
            const y=b.enabled?(b[k]??neutral[k]):neutral[k]
            f[k]=x+(y-x)*t
        }
        if(a.color!==b.color||a.colorMode!==b.colorMode){
            const x=tint(a),y=tint(b)
            f.color=Qt.rgba(x.r+(y.r-x.r)*t,x.g+(y.g-x.g)*t,x.b+(y.b-x.b)*t,1).toString()
            f.colorMode="custom"
        }
        f.transition=[bits(a,"look"),bits(b,"look"),bits(a,"motion"),bits(b,"motion"),t]
        return f
    }
    function editable(f){
        if(!f.transition)return f
        // Preserve interpolated slider values when inserting an intermediate key.
        const manual=Object.assign({},f.manual??{})
        for(const k in neutral)manual[k]=f[k]
        if(f.color){manual.color=f.color;manual.colorMode=f.colorMode}
        return Object.assign({},f,{manual})
    }
    function pose(item){
        const fx=Object.assign({},editable(item.fx??{}))
        delete fx.lanes;delete fx.keys;delete fx.cycle;delete fx.transition
        const result={fx}
        for(const k in transform)result[k]=item[k]??transform[k]
        return result
    }
    function animated(item){return !!(item?.keys?.length||item?.lanes)}
    function read(state,id){
        if(id==="position")return [state.cx??.5,state.cy??.5]
        if(id==="fx")return pose(state).fx
        if(id==="fx.color")return state.fx?.colorMode==="accent"||!state.fx?.color?"accent":state.fx.color
        if(id.startsWith("fx."))return state.fx?.[id.slice(3)]??neutral[id.slice(3)]
        return state[id]??transform[id]
    }
    // Old snapshots are expanded only for the editor. Playback keeps its
    // original binary search until the first edit writes separate tracks.
    function split(item,character){
        if(item?.lanes)return item.lanes
        const lanes={}
        if(item?.keys?.length)for(const id of (character?["fx"]:basic)){
            lanes[id]={cycle:item.cycle!==false,keys:item.keys.map(k=>({at:k.at,ease:k.ease,v:read(k.pose,id)}))}
        }
        return lanes
    }
    function summary(lanes){
        const entries=new Map()
        for(const id in lanes)for(const key of lanes[id].keys)
            if(!entries.has(key.at))entries.set(key.at,key)
        return Array.from(entries.values()).sort((a,b)=>a.at-b.at)
    }
    function interval(lane,frame,count){
        const list=lane.keys
        let lo=0,hi=list.length
        while(lo<hi){
            const mid=(lo+hi)>>1
            if(list[mid].at<=frame)lo=mid+1
            else hi=mid
        }
        const loop=lane.cycle!==false
        const a=list[lo-1]??(loop?list[list.length-1]:list[0])
        const b=list[lo]??(loop?list[0]:a)
        const span=b.at-a.at+(b.at<a.at?count:0)
        const u=(frame-a.at+(frame<a.at?count:0))/Math.max(1,span)
        return {a,b,t:span<=0?0:curve(Math.max(0,Math.min(1,u)),a.ease)}
    }
    function sample(lane,id,frame,count){
        const pair=interval(lane,frame,count),a=pair.a.v,b=pair.b.v,t=pair.t
        if(!t)return a
        if(id==="position")return [a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t]
        if(id==="fx")return blendFx(a,b,t)
        if(id==="fx.color"){
            if(a===b)return a
            const x=a==="accent"?Colours.palette.primary:Qt.tint(a,"transparent")
            const y=b==="accent"?Colours.palette.primary:Qt.tint(b,"transparent")
            return Qt.rgba(x.r+(y.r-x.r)*t,x.g+(y.g-x.g)*t,x.b+(y.b-x.b)*t,1).toString()
        }
        return a+(b-a)*t
    }
    function effects(base,lanes,frame,count,includeDetails=true){
        const result=Object.assign({},lanes?.fx?sample(lanes.fx,"fx",frame,count):base)
        delete result.lanes;delete result.keys;delete result.cycle
        if(includeDetails)for(const id in lanes){
            if(!id.startsWith("fx."))continue
            const k=id.slice(3)
            result[k]=sample(lanes[id],id,frame,count)
            if(k==="color"){result.colorMode=result.color==="accent"?"accent":"custom";if(result.color==="accent")delete result.color}
            if(result.enabled===undefined)result.enabled=true
        }
        return result
    }
    function value(item,frame,count){
        if(item?.lanes){
            const result=Object.assign({},item)
            for(const id in item.lanes){
                if(id==="fx"||id.startsWith("fx."))continue
                const v=sample(item.lanes[id],id,frame,count)
                if(id==="position"){result.cx=v[0];result.cy=v[1]}
                else result[id]=v
            }
            result.fx=effects(item.fx,item.lanes,frame,count)
            return result
        }
        if(!item?.keys?.length)return item
        const pair=interval(item,frame,count),a=pair.a,b=pair.b,t=pair.t
        const result=Object.assign({},item,a.pose)
        if(t>0){
            for(const k in transform){
                const x=a.pose[k]??transform[k]
                result[k]=x+((b.pose[k]??transform[k])-x)*t
            }
            result.fx=blendFx(a.pose.fx,b.pose.fx,t)
        }
        return result
    }
    function effect(f,frame,count){
        if(f?.lanes)return effects(f,f.lanes,frame,count)
        return f?.keys?.length?value({fx:f,keys:f.keys,cycle:f.cycle},frame,count).fx:f
    }
}
