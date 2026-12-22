#pragma once

#include <QJsonObject>

#include "core/astro/AstroCalcContext.hpp"

namespace ohosastro
{
class JobControl;
}

// Pure worker job builders. They run on the astronomy worker thread and may
// only use immutable snapshots in ctx/options (no StelCore/StelApp/Qt GUI).
QJsonObject ohosBuildEarthEclipsesJob(const astro::AstroCalcContext& ctx, const QJsonObject& options,
	ohosastro::JobControl& control);
QJsonObject ohosBuildOffEarthEclipsesJob(const astro::AstroCalcContext& ctx, const QJsonObject& options,
	ohosastro::JobControl& control);
QJsonObject ohosBuildEarthPlanetaryTransitsJob(const astro::AstroCalcContext& ctx, const QJsonObject& options,
	ohosastro::JobControl& control);
QJsonObject ohosBuildOffEarthPlanetaryTransitsJob(const astro::AstroCalcContext& ctx, const QJsonObject& options,
	ohosastro::JobControl& control);
QJsonObject ohosBuildEclipseAtLocationJob(const astro::AstroCalcContext& ctx, const QJsonObject& options);
QJsonObject ohosBuildEarthEclipseMapJob(const astro::AstroCalcContext& ctx, const QJsonObject& options);
