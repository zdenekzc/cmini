

TARGET = c-stencils.bin

TEMPLATE = app

QT += core gui widgets

INCLUDEPATH += utils .

SOURCES += \
           utils/conv.cc \
           utils/envio.cc \
           utils/inf.cc \
           utils/str.cc \
           utils/textio.cc \
           code-desc.cc \
           code-impl.cc \
           code-input.cc \
           code-output.cc \
           code.cc \
           elem-impl.cc \
           elem.cc \
           fact.cc \
           field.cc \
           flexible.cc \
           stencil.cc \
           template.cc \
           win/win.cc

HEADERS += \
           utils/collection.h \
           utils/containers.h \
           utils/conv.h \
           utils/dictionary.h \
           utils/envio.h \
           utils/inf.h \
           utils/msglevel.h \
           utils/sequence.h \
           utils/std.h \
           utils/str.h \
           utils/textio.h \
           access.h \
           code.h \
           elem.h \
           fact.h \
           field.h \
           flexible.h \
           groups.h \
           stencil.h \
           template.h \
           win/win.h

FORMS   += win/win.ui
