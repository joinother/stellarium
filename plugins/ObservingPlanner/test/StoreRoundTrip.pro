QT = core
CONFIG += console c++17
CONFIG -= app_bundle
TEMPLATE = app
TARGET = StoreRoundTrip

INCLUDEPATH += ../../../src/core

SOURCES += \
    StoreRoundTrip.cpp \
    StelFileMgrStub.cpp \
    ../src/ObservingPlannerCodec.cpp \
    ../src/ObservingPlannerIO.cpp \
    ../src/ObservationLogStore.cpp \
    ../src/ObservationPlanStore.cpp

HEADERS += \
    ../src/ObservingPlannerCodec.hpp \
    ../src/ObservingPlannerIO.hpp \
    ../src/ObservingPlannerTypes.hpp \
    ../src/ObservationLogStore.hpp \
    ../src/ObservationPlanStore.hpp
