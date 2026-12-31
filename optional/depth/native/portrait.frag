#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 rectUv;
    vec4 texel;
    vec4 line;
    vec4 halo;
    vec4 shade;
    vec4 tones;
    vec4 filterParams;
    vec4 motion;
    vec4 ink;
    vec4 blendCodes;
};
layout(binding=1) uniform sampler2D backdrop;
layout(binding=2) uniform sampler2D matte;
float alpha(vec2 p,float lod) {
    if(any(lessThan(p,vec2(0)))||any(greaterThan(p,vec2(1))))return 0.;
    vec4 v=textureLod(matte,p,lod);
    return texel.w>0.5?v.a:v.r;
}
float soft(vec2 p,float radius) {
    float lod=log2(max(1.,radius*texel.z*.75));
    vec2 d=texel.xy*radius*.45;
    return .25*(alpha(p+d,lod)+alpha(p-d,lod)+alpha(p+vec2(-d.x,d.y),lod)+alpha(p+vec2(d.x,-d.y),lod));
}
vec3 hue(vec3 c,float angle) {
    vec3 n=vec3(.57735027);
    return c*cos(angle)+cross(n,c)*sin(angle)+n*dot(n,c)*(1.-cos(angle));
}
// Qt also targets GLSL 120 and ESSL 100, which lack bitwise operators.
float hasFlag(float code,float flag){return mod(floor(code/flag),2.0);}
vec3 applyLook(vec3 col,float f,float l,vec3 tint){
        vec3 alt=col;
        if(hasFlag(f,1.)>0.5)alt=vec3(l);
        if(hasFlag(f,2.)>0.5)alt=vec3(1.14,.94,.71)*dot(alt,vec3(.2126,.7152,.0722));
        if(hasFlag(f,4.)>0.5)alt=mix(vec3(.045,.018,.12),tint,clamp(dot(alt,vec3(.2126,.7152,.0722))*1.25,0.,1.));
        if(hasFlag(f,8.)>0.5)alt=floor(alt*5.+.5)/5.;
        if(hasFlag(f,16.)>0.5)alt=1.-alt;
        if(hasFlag(f,32.)>0.5)alt=alt*vec3(.79,1.05,1.16)+vec3(.02,.04,.06);
        if(hasFlag(f,64.)>0.5)alt=mix(alt*vec3(.7,.95,1.12),alt*vec3(1.19,.99,.75),smoothstep(.2,.8,l));
    return alt;
}
float weight(int flag) {
    return mix(hasFlag(motion.y,float(flag)),hasFlag(blendCodes.y,float(flag)),blendCodes.z);
}
void main() {
    vec2 uv=qt_TexCoord0;
    vec2 p=(uv-rectUv.xy)/rectUv.zw;
    float a=alpha(p,0.);
    bool media=texel.w>0.5;
    vec4 raw=texture(backdrop,uv);
    vec3 original=media?raw.rgb/max(raw.a,0.00001):raw.rgb;
    vec3 c=media?vec3(0.):original;
    float coverage=media?0.:1.;
    float t=motion.x;
    vec3 tint=ink.rgb;
    tint=mix(tint,hue(tint,t+uv.y*3.14),weight(2));
    float pulse=mix(1.,.65+.35*cos(t),weight(1));
    if(shade.x>0.){
        float sh=soft(p-shade.yz*texel.xy,shade.w)*shade.x;
        c*=1.-sh;
        coverage+=sh*(1.-coverage);
    }
    if(halo.x>0.){
        float g=soft(p,halo.y);
        float power=min(1.,g*2.2*halo.x*pulse);
        c=mix(c,tint,power);
        coverage+=power*(1.-coverage);
    }
    if(line.x>0. && a<1.){
        float outer=0.;
        for(int i=0;i<12;i++){
            float z=float(i)*.52359878;
            vec2 d=texel.xy*vec2(cos(z),sin(z))*line.x;
            outer=max(outer,max(alpha(p+d,0.),alpha(p+.5*d,0.)));
        }
        float power=outer*line.y*pulse;
        c=mix(c,tint,power);
        coverage+=power*(1.-coverage);
    }
    if(a>0.){
        vec3 col=(original-.5)*tones.y+.5+tones.x+vec3(.12,.02,-.12)*tones.w;
        float l=dot(col,vec3(.2126,.7152,.0722));
        col=mix(vec3(l),col,tones.z);
        col=hue(col,filterParams.x);
        float f=filterParams.y;
        vec3 alt=applyLook(col,f,l,tint);
        if(blendCodes.z>0. && f!=blendCodes.x)
            alt=mix(alt,applyLook(col,blendCodes.x,l,tint),blendCodes.z);
        col=mix(col,alt,filterParams.z);
        if(halo.z>0.)col+=tint*halo.z*(1.-soft(p,halo.y))*pulse;
        if(weight(4)>0.)col+=weight(4)*tint*motion.z*exp(-pow(abs(fract(.51*uv.x+.28*uv.y-t/6.283)-.5)*15.,2.));
        if(weight(8)>0.)col*=1.-weight(8)*motion.z*.35*(.5+.5*cos(gl_FragCoord.y*1.57-t*3.));
        if(weight(16)>0.)col=mix(col,hue(col,t),motion.z*weight(16));
        c=mix(c,clamp(col,0.,1.),a);
        coverage+=a*(1.-coverage);
    }
    fragColor=vec4(clamp(c,0.,coverage),coverage)*qt_Opacity;
}
