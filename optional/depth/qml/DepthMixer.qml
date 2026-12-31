pragma ComponentBehavior: Bound
import QtQuick

// Flat render parameters stay readable by older history entries. The recipe
// is retained separately so changing a slider never drops selected presets.
QtObject {
    readonly property var presets:[
        ["Стикер",{outline:5,shadow:55,dx:4,dy:6,blur:4,saturation:116}],
        ["Закат",{glow:55,rim:40,radius:28,look:7,warmth:26}],
        ["Неон",{outline:2,glow:95,radius:24,rim:48,motion:1}],
        ["Нуар",{shadow:76,look:1,contrast:130,outline:1}],
        ["Голограмма",{look:3,motion:4,amount:80,glow:48,outline:1}],
        ["Призма",{outline:3,radius:28,glow:72,rim:24,motion:2}]
    ]
    function chosen(f){return f.stack??(f.preset?[f.preset]:[])}
    function bits(f,key){return f[key+"Bits"]??(f[key]?1<<(f[key]-1):0)}
    function recipe(f){
        if(f.manual)return Object.assign({},f.manual)
        const manual=Object.assign({},f)
        const old=presets.find(p=>p[0]===f.preset)
        if(old)for(const k in old[1])if(manual[k]===old[1][k])delete manual[k]
        for(const k of ["preset","enabled","stack"])delete manual[k]
        return manual
    }
    function combine(stack,manual,enabled=true){
        const result={stack,manual,enabled,lookBits:0,motionBits:0}
        for(const name of stack){
            const preset=presets.find(p=>p[0]===name)?.[1]??{}
            for(const k in preset){
                if(k==="motion"||k==="look")result[k+"Bits"]|=1<<(preset[k]-1)
                else if(["outline","glow","shadow","rim"].includes(k))result[k]=Math.max(result[k]??0,preset[k])
                else result[k]=preset[k]
            }
        }
        for(const k of ["look","motion"]){
            const base=result[k+"Bits"]
            result[k+"Bits"]=(base|bits(manual,k)|(manual[k+"On"]??0))&~(manual[k+"Off"]??0)
        }
        return Object.assign(result,manual)
    }
    function toggle(f,name){
        const list=chosen(f)
        return combine(list.includes(name)?list.filter(v=>v!==name):list.concat([name]),recipe(f))
    }
    function edit(f,key,value){
        const m=recipe(f)
        if(key==="color")m.colorMode="custom"
        if(key==="look"||key==="motion"){
            const bit=value?1<<(value-1):0
            const active=bits(f,key)
            delete m[key];delete m[key+"Bits"]
            if(!bit){m[key+"Off"]=active|(m[key+"Off"]??0);m[key+"On"]=0}
            else if(active&bit){m[key+"Off"]=(m[key+"Off"]??0)|bit;m[key+"On"]=(m[key+"On"]??0)&~bit}
            else{m[key+"On"]=(m[key+"On"]??0)|bit;m[key+"Off"]=(m[key+"Off"]??0)&~bit}
        }else if(key!=="enabled")m[key]=value
        return combine(chosen(f),m,key==="enabled"?value:true)
    }
}
