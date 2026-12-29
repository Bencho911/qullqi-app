# El latido cuenta las fallas del lector de avisos con su archivo y su línea, nunca con su contenido.
# Sin esto, en la versión de la tienda no dirían dónde fue.
-keepnames class co.inti.app.capture.**
-keepattributes SourceFile,LineNumberTable
