#include <atomic>
#include <QtQuick/QQuickPaintedItem>
#include <QtQuick/QQuickItemGrabResult>
#include <QtQml/QQmlExtensionPlugin>
#include <QtMultimedia/QVideoSink>
#include <QtMultimedia/QVideoFrame>
#include <QtCore/QCryptographicHash>
#include <QtCore/QFileSystemWatcher>
#include <QtCore/QJsonDocument>
#include <QtCore/QJsonArray>
#include <QtCore/QTimer>
#include <QtCore/QPointer>
#include <QtCore/QDir>
#include <QtCore/QtEndian>
#include <QtGui/QPainter>

class DepthMask : public QQuickPaintedItem {
    Q_OBJECT
    Q_PROPERTY(QString path READ path WRITE setPath NOTIFY pathChanged)
    Q_PROPERTY(QQuickItem* output READ output WRITE setOutput NOTIFY outputChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(QVariantMap settings READ settings NOTIFY settingsChanged)
    Q_PROPERTY(double cycleSeconds READ cycleSeconds NOTIFY settingsChanged)
    Q_PROPERTY(int frameCount READ frameCount NOTIFY settingsChanged)
    Q_PROPERTY(int frame READ frame NOTIFY frameChanged)
    Q_PROPERTY(QString draft READ draft WRITE setDraft NOTIFY draftChanged)
    Q_PROPERTY(bool preview READ preview WRITE setPreview NOTIFY previewChanged)
    bool m_preview=false;
    std::atomic_bool pending=false;
    QString m_path, m_draft;
    QPointer<QQuickItem> m_output;
    QPointer<QVideoSink> sink;
    QFileSystemWatcher watch;
    QFile file;
    QImage mask;
    QVariantMap opts;
    QList<qint64> times, offsets;
    int index=-1;
    QString dir=QDir::homePath()+"/.local/share/novae-depth/data";
    void clearFrame(){
        if(index<0) return;
        index=-1;
        mask={};
        update();
        emit readyChanged();
        emit frameChanged();
    }
    void display(qint64 pts){
        if(pts<0 || times.isEmpty() || !file.isOpen()){clearFrame();return;}
        int n=std::upper_bound(times.begin(),times.end(),pts+500)-times.begin()-1;
        if(n<0){clearFrame();return;}
        if(n==index)return;
        auto size=offsets[n+1]-offsets[n];
        if(size<=4 || size>5000000 || !file.seek(offsets[n])){clearFrame();return;}
        auto compressed=file.read(size);

        int w=opts.value("width").toInt(),h=opts.value("height").toInt();
        if(compressed.size()!=size || qFromBigEndian<quint32>(compressed.constData())!=quint32(w*h)){clearFrame();return;}
        auto pixels=qUncompress(compressed);
        if(pixels.size()!=w*h){clearFrame();return;}
        bool was=ready();
        mask=QImage(reinterpret_cast<const uchar*>(pixels.data()),w,h,w,QImage::Format_Grayscale8).copy();
        index=n;
        update();
        if(!was) emit readyChanged();
        emit frameChanged();
    }
    void load(){
        clearFrame();
        file.close();opts.clear();times.clear();offsets.clear();
        emit settingsChanged();
        if(m_path.isEmpty())return;
        auto key=QString::fromLatin1(QCryptographicHash::hash(m_path.toUtf8(),QCryptographicHash::Sha256).toHex());
        QFile f(m_draft.isEmpty()?dir+"/"+key+".json":m_draft);
        if(!f.open(QIODevice::ReadOnly)||f.size()>16000000)return;
        auto json=QJsonDocument::fromJson(f.readAll()).toVariant().toMap();
        QFileInfo src(m_path);
        if(!src.exists()||json["path"].toString()!=m_path||json["mtime"].toLongLong()!=src.lastModified().toMSecsSinceEpoch()||json["size"].toLongLong()!=src.size())return;
        int w=json["width"].toInt(),h=json["height"].toInt();
        if(w<=0||h<=0||w>3840||h>3840||w*h>8294400)return;
        opts=json;
        opts.remove("times");opts.remove("offsets");opts.remove("actions");
        emit settingsChanged();
        if(!m_preview && !opts["enabled"].toBool())return;
        const auto name=json["pack"].toString();
        if(name.contains('/')||!name.endsWith(".bin"))return;
        file.setFileName(QFileInfo(f).absolutePath()+"/"+name);
        if(!file.open(QIODevice::ReadOnly))return;
        for(auto t:json["times"].toList())times.append(t.toLongLong());
        for(auto o:json["offsets"].toList())offsets.append(o.toLongLong());
        if(offsets.size()!=times.size()+1||!std::is_sorted(times.begin(),times.end())||
           !std::is_sorted(offsets.begin(),offsets.end())||offsets.last()!=file.size()){file.close();return;}
        emit settingsChanged();
        if(sink)display(sink->videoFrame().startTime());
        else display(0);
    }
public:
    DepthMask(){
        QDir().mkpath(dir);
        watch.addPath(dir);
        connect(&watch,&QFileSystemWatcher::directoryChanged,this,[this]{if(m_draft.isEmpty())load();});
    }
    QString path() const{return m_path;}
    QString draft() const{return m_draft;}
    QQuickItem* output()const{return m_output;}
    bool preview()const{return m_preview;}
    void setPreview(bool value){
        if(value==m_preview)return;
        m_preview=value;
        emit previewChanged();
        if(!opts.isEmpty()&&!opts.value("enabled").toBool())load();
    }
    bool ready()const{return index>=0;}
    double cycleSeconds()const{return times.size()>1?times.last()*1e-6*times.size()/(times.size()-1):0.;}
    int frameCount()const{return int(times.size());}
    int frame()const{return index;}
    QVariantMap settings()const{return opts;}
    void setPath(const QString& v){if(m_path!=v){m_path=v;emit pathChanged();load();}}
    void setDraft(const QString& v){if(m_draft!=v){m_draft=v;emit draftChanged();load();}}
    void setOutput(QQuickItem *v){
        if(sink)disconnect(sink,nullptr,this,nullptr);
        m_output=v;
        sink=v?qvariant_cast<QVideoSink*>(v->property("videoSink")):nullptr;
        if(sink){
            // Only the latest timestamp matters. Never queue decoded video
            // frames when the GUI is slower than the decoder.
            connect(sink,&QVideoSink::videoFrameChanged,this,[this]{
                if(pending.exchange(true))return;
                QMetaObject::invokeMethod(this,[this]{
                    pending=false;
                    if(sink)display(sink->videoFrame().startTime());
                },Qt::QueuedConnection);
            },Qt::DirectConnection);
            display(sink->videoFrame().startTime());
        }else if(!times.isEmpty() && times.size()>1)clearFrame();
        emit outputChanged();
    }
    Q_INVOKABLE void sampleWall(QQuickItem *wall, double x, double y) {
        auto grab=wall ? wall->grabToImage() : QSharedPointer<QQuickItemGrabResult>();
        if(!grab){ emit sampled({}); return; }
        auto *request=new QObject(this);
        connect(grab.data(), &QQuickItemGrabResult::ready, request, [this,request,grab,x,y] {
            auto image=grab->image();
            request->deleteLater();
            if(image.isNull()){ emit sampled({}); return; }
            auto col=image.pixelColor(qBound(0,int(x*image.width()),image.width()-1),
                                      qBound(0,int(y*image.height()),image.height()-1));
            emit sampled(col.name());
        });
    }
    void paint(QPainter *p)override{if(!mask.isNull())p->drawImage(boundingRect(),mask);}
signals:
    void previewChanged();
    void sampled(QString hex);
    void pathChanged();void readyChanged();void settingsChanged();void outputChanged();void frameChanged();void draftChanged();
};
class Plugin : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void registerTypes(const char* uri)override{qmlRegisterType<DepthMask>(uri,1,0,"DepthMask");}
};
#include "depth.moc"
