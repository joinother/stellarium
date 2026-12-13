INCLUDE_DIRECTORIES(.)

LINK_DIRECTORIES(${BUILD_DIR}/src)

SET(ObservingPlanner_SRCS
     ObservingPlanner.hpp
     ObservingPlanner.cpp
     ObservingPlannerCodec.hpp
     ObservingPlannerCodec.cpp
     ObservingPlannerIO.hpp
     ObservingPlannerIO.cpp
     ObservingPlannerTypes.hpp
     ObservationLogStore.hpp
     ObservationLogStore.cpp
     ObservationPlanStore.hpp
     ObservationPlanStore.cpp
)

ADD_LIBRARY(ObservingPlanner-static STATIC ${ObservingPlanner_SRCS})
SET_TARGET_PROPERTIES(ObservingPlanner-static PROPERTIES OUTPUT_NAME "ObservingPlanner")
TARGET_LINK_LIBRARIES(ObservingPlanner-static Qt${QT_VERSION_MAJOR}::Core Qt${QT_VERSION_MAJOR}::Gui)
SET_TARGET_PROPERTIES(ObservingPlanner-static PROPERTIES COMPILE_FLAGS "-DQT_STATICPLUGIN")
ADD_DEPENDENCIES(AllStaticPlugins ObservingPlanner-static)

SET_TARGET_PROPERTIES(ObservingPlanner-static PROPERTIES FOLDER "plugins/ObservingPlanner")
