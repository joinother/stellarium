QT = core
CONFIG += console c++17
CONFIG -= app_bundle
TEMPLATE = app
TARGET = CodecRoundTrip

SOURCES += \
    CodecRoundTrip.cpp \
    ../src/ObservingPlannerCodec.cpp

HEADERS += \
    ../src/ObservingPlannerCodec.hpp \
    ../src/ObservingPlannerTypes.hpp
