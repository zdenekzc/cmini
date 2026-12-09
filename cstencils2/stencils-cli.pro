# command-line translator (main-code.cc) without the Qt GUI

TARGET = cstencil-cli.bin

TEMPLATE = app

QT += core

INCLUDEPATH += utils .

SOURCES += \
           utils/conv.cc \
           utils/envio.cc \
           utils/inf.cc \
           utils/str.cc \
           utils/textio.cc \
           code.cc \
           elem.cc \
           fact.cc \
           field.cc \
           flexible.cc \
           stencil.cc \
           template.cc \
           main-code.cc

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
           template.h
