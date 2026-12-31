#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 area;
    vec4 style;
    vec2 pixel;
    vec2 down;
};
layout(binding=1) uniform sampler2D source;
layout(binding=2) uniform sampler2D matte;
float alphaAt(vec2 uv) {
    if(any(lessThan(uv,vec2(0))) || any(greaterThan(uv,vec2(1))))return 0.;
    return texture(matte,uv).r;
}
float edge(vec2 p) {
    float a=alphaAt(p);
    if(abs(style.y)<0.1)return a;
    vec2 d=pixel*abs(style.y);
    vec4 b=vec4(alphaAt(p+vec2(d.x,0)),alphaAt(p-vec2(d.x,0)),alphaAt(p+vec2(0,d.y)),alphaAt(p-vec2(0,d.y)));
    return style.y>0.?max(a,max(max(b.x,b.y),max(b.z,b.w))):min(a,min(min(b.x,b.y),min(b.z,b.w)));
}
void main() {
    vec2 p=area.xy+qt_TexCoord0.x*area.zw+qt_TexCoord0.y*down;
    float a=edge(p);
    if(style.z>0.) {
        vec2 d=style.z*pixel;
        a=.4*a+.15*(edge(p+vec2(d.x,0))+edge(p-vec2(d.x,0))+edge(p+vec2(0,d.y))+edge(p-vec2(0,d.y)));
    }
    fragColor=texture(source,qt_TexCoord0)*qt_Opacity*(1.-style.x*a);
}
