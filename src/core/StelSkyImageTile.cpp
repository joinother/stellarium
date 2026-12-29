/*
 * Copyright (C) 2008 Fabien Chereau
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Suite 500, Boston, MA  02110-1335, USA.
 */

#include "StelSkyImageTile.hpp"
#include "StelTextureMgr.hpp"
#include "StelApp.hpp"
#include "StelFileMgr.hpp"
#include "StelUtils.hpp"
#include "StelTexture.hpp"
#include "StelProjector.hpp"
#include "StelToneReproducer.hpp"
#include "StelCore.hpp"
#include "StelSkyDrawer.hpp"
#include "StelPainter.hpp"
#include "StelModuleMgr.hpp"
#include "SolarSystem.hpp"
#include <QFileInfo>
#include <QDebug>

#include <cstdio>

StelSkyImageTile::StelSkyImageTile()
{
	initCtor();
}

void StelSkyImageTile::initCtor()
{
	minResolution = -1;
	luminance = -1;
	alphaBlend = false;
	normalAlphaBlend = false;
	noTexture = false;
	texFader = Q_NULLPTR;
	birthJD = -1e10;
	withAberration = true;
	decimation = 1;
	flagVisible = true;
	viewportCandidate = false;
	textureRetryCount = 0;
	nextTextureRetryTime = 0.0;
}

// Constructor
StelSkyImageTile::StelSkyImageTile(const QString& url, StelSkyImageTile* parent, int decimateBy) : MultiLevelJsonBase(parent)
{
	initCtor();
	decimation=decimateBy;
	if (parent)
	{
		luminance = parent->luminance;
		alphaBlend = parent->alphaBlend;
		normalAlphaBlend = parent->normalAlphaBlend;
	}
	initFromUrl(url);
}

// Constructor from a map used for JSON files with more than 1 level
StelSkyImageTile::StelSkyImageTile(const QVariantMap& map, StelSkyImageTile* parent, int decimateBy) : MultiLevelJsonBase(parent)
{
	initCtor();
	decimation=decimateBy;
	if (parent)
	{
		luminance = parent->luminance;
		alphaBlend = parent->alphaBlend;
		normalAlphaBlend = parent->normalAlphaBlend;
	}
	initFromQVariantMap(map);
}

// Destructor
StelSkyImageTile::~StelSkyImageTile()
{
}

void StelSkyImageTile::draw(StelCore* core, StelPainter& sPainter, float opacity)
{
	Q_UNUSED(opacity)
	const StelProjectorP prj = core->getProjection(StelCore::FrameJ2000);

	// compute aberration correction vector
	Vec3d vel(0.0);
	if ((core) && (core->getUseAberration()) && (core->getCurrentPlanet()) && (withAberration))
	{
		vel = core->getAberrationVec(core->getJDE());
	}

	const float limitLuminance = core->getSkyDrawer()->getSkyObjectLimitLuminance();
	QMultiMap<double, StelSkyImageTile*> result;
	resetViewportCandidates();
	// TODO: adjust that viewportconvexpolygon by aberration to select the right tiles.
	// I thought the viewportpolygon needs to be enlarged just a bit. (I use 20 arcseconds here as estimate of max. aberration from earth.)
	//getTilesToDraw(result, core, prj->getViewportConvexPolygon(0,0)->getEnlarged(20./3600.*M_PI_180 *core->getAberrationFactor()), limitLuminance, true);
	// Use the actual viewport so that only visible images enter the texture queue.
	// The all-sky region makes every deep-sky image eligible on every frame.
	getTilesToDraw(result, core, prj->getViewportConvexPolygon(0, 0), limitLuminance, true);

	// The tiles are selected on the whole sky (see above), but a tile is only drawn, and so its texture
	// only requested, if StelPainter::drawSphericalRegion() may draw one of its polygons with this painter.
	// Otherwise the textures of all the tiles of the sky whose resolution limit is reached would be requested
	// in every frame, delaying textures that are in view, although the painter would draw none of them.
	const QList<StelSkyImageTile*> toDraw = selectTilesToDrawAndUpdateProgress(result, sPainter.getProjector()->getBoundingCap());

	static int drawProbeFrame = 0;
	if ((drawProbeFrame++ % 120) == 0)
	{
		int numToBeLoaded=0;
		for (const auto* t : std::as_const(toDraw))
			if (t->isReadyToDisplay()==false)
				++numToBeLoaded;
		qInfo() << "[dso-textures] viewport candidates=" << toDraw.size()
				<< "pending=" << numToBeLoaded;
	}

	// Draw dark-dust alpha-blended tiles first (occluding Milky Way), then additive DSOs
	for (auto* tile : std::as_const(toDraw))
	{
		if (tile->normalAlphaBlend)
			tile->drawTile(core, sPainter, vel);
	}
	sPainter.setBlending(true, GL_ONE, GL_ONE);
	for (auto* tile : std::as_const(toDraw))
	{
		if (!tile->normalAlphaBlend)
			tile->drawTile(core, sPainter, vel);
	}

	deleteUnusedSubTiles();
}

QList<StelSkyImageTile*> StelSkyImageTile::tilesInView(const QMultiMap<double, StelSkyImageTile*>& tiles, const SphericalCap& viewportCap)
{
	const auto mayBeVisible = [&viewportCap](const StelSkyImageTile* tile)
	{
		if (tile->skyConvexPolygons.isEmpty())
			return true;
		for (const auto& poly : tile->skyConvexPolygons)
			if (StelPainter::mayDrawSphericalRegion(viewportCap, *poly))
				return true;
		return false;
	};

	// In drawing order
	QList<StelSkyImageTile*> inView;
	auto i = tiles.end();
	while (i!=tiles.begin())
	{
		--i;
		if (mayBeVisible(i.value()))
			inView.append(i.value());
	}
	return inView;
}

QList<StelSkyImageTile*> StelSkyImageTile::selectTilesToDrawAndUpdateProgress(const QMultiMap<double, StelSkyImageTile*>& tiles, const SphericalCap& viewportCap)
{
	const QList<StelSkyImageTile*> toDraw = tilesInView(tiles, viewportCap);
	int numToBeLoaded=0;
	for (const auto* t : toDraw)
		if (t->isReadyToDisplay()==false)
			++numToBeLoaded;
	updatePercent(static_cast<int>(toDraw.size()), numToBeLoaded);
	return toDraw;
}

// Return the list of tiles which should be drawn.
void StelSkyImageTile::getTilesToDraw(QMultiMap<double, StelSkyImageTile*>& result, StelCore* core, const SphericalRegionP& viewPortPoly, float limitLuminance, bool recheckIntersect)
{
#ifndef NDEBUG
	// When this method is called, we can assume that:
	// - the parent tile min resolution was reached
	// - the parent tile is intersecting FOV
	// - the parent tile is not scheduled for deletion
	const StelSkyImageTile* parent = qobject_cast<StelSkyImageTile*>(QObject::parent());
	if (parent!=Q_NULLPTR)
	{
		Q_ASSERT(isDeletionScheduled()==false);
		const double degPerPixel = 1./core->getProjection(StelCore::FrameJ2000)->getPixelPerRadAtCenter()*M_180_PI;
		Q_ASSERT(degPerPixel<parent->minResolution);

		Q_ASSERT(parent->isDeletionScheduled()==false);
	}
#endif

	// Descriptor and missing-file errors are terminal. Decode/upload errors
	// live on StelTexture and are retried below with a small backoff.
	if (errorOccured)
		return;

	// The JSON file is currently being downloaded
	if (downloading)
	{
		//qDebug() << "Downloading " << contructorUrl;
		return;
	}

	if (luminance>0 && luminance<limitLuminance)
	{
		// Schedule a deletion
		scheduleChildsDeletion();
		return;
	}

	if (birthJD>-1e10 && birthJD>core->getJD())
	{
		// Schedule a deletion
		scheduleChildsDeletion();
		return;
	}

	if (flagVisible == false)
	{
		// Schedule a deletion
		scheduleChildsDeletion();
		return;
	}

	// Check that we are in the screen
	bool fullInScreen = true;
	bool intersectScreen = false;
	if (recheckIntersect)
	{
		if (skyConvexPolygons.isEmpty())
		{
			// If no polygon is defined, we assume that the tile covers the whole sky
			fullInScreen=false;
			intersectScreen=true;
		}
		else
		{
			for (const auto& poly : std::as_const(skyConvexPolygons))
			{
				if (viewPortPoly->contains(poly))
				{
					intersectScreen = true;
				}
				else
				{
					fullInScreen = false;
					if (viewPortPoly->intersects(poly))
						intersectScreen = true;
				}
			}
		}
	}
	// The tile is outside screen
	if (fullInScreen==false && intersectScreen==false)
	{
		// Schedule a deletion
		scheduleChildsDeletion();
		return;
	}

	// The tile is in screen, and it is a precondition that its resolution is higher than the limit
	// make sure that it's not going to be deleted
	cancelDeletion();

	if (noTexture==false)
	{
		viewportCandidate = true;
		if (tex && tex->hasError())
		{
			const double now = StelApp::getTotalRunTime();
			if (textureRetryCount < 2 && now >= nextTextureRetryTime)
			{
				++textureRetryCount;
				nextTextureRetryTime = now + (textureRetryCount == 1 ? 2.0 : 8.0);
				qWarning() << "[dso-textures] retry" << textureRetryCount
						   << QFileInfo(absoluteImageURI).fileName()
						   << tex->getErrorMessage();
				tex.clear();
			}
		}
		if (!tex)
		{
			// The tile has an associated texture, but it is not yet loaded: load it now
			StelTextureMgr& texMgr=StelApp::getInstance().getTextureManager();
			tex = texMgr.createTextureThread(absoluteImageURI, StelTexture::Params().enableMipmapGen().setDecimation(decimation));
			if (!tex)
			{
				qWarning() << "Can't create tile: " << absoluteImageURI;
				errorOccured = true;
				return;
			}
		}

		// The tile is in screen and has a texture: every test passed :) The tile will be displayed
		result.insert(minResolution, this);
	}

	// Check if we reach the resolution limit
	const float degPerPixel = 1.f/core->getProjection(StelCore::FrameJ2000)->getPixelPerRadAtCenter()*M_180_PIf;
	if (degPerPixel < minResolution)
	{
		if (subTiles.isEmpty() && !subTilesUrls.isEmpty())
		{
			// Load the sub tiles because we reached the maximum resolution and they are not yet loaded
			for (const auto& s : std::as_const(subTilesUrls))
			{
				StelSkyImageTile* nt;
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
				if (s.metaType()==QMetaType(QMetaType::QVariantMap))
#else
				if (s.type()==QVariant::Map)
#endif
					nt = new StelSkyImageTile(s.toMap(), this, decimation);
				else
				{
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
					Q_ASSERT(s.metaType()==QMetaType(QMetaType::QString));
#else
					Q_ASSERT(s.type()==QVariant::String);
#endif
					nt = new StelSkyImageTile(s.toString(), this, decimation);
				}
				subTiles.append(nt);
			}
		}
		// Try to add the subtiles
		for (auto* tile : std::as_const(subTiles))
		{
			qobject_cast<StelSkyImageTile*>(tile)->getTilesToDraw(result, core, viewPortPoly, limitLuminance, !fullInScreen);
		}
	}
	else
	{
		// The subtiles should not be displayed because their resolution is too high
		scheduleChildsDeletion();
	}
}

// Draw the image on the screen.
// Assume GL_TEXTURE_2D is enabled
bool StelSkyImageTile::drawTile(StelCore* core, StelPainter& sPainter, const Vec3d &vel)
{
	if (!tex->bind())
		return false;

	if (!texFader)
	{
		texFader = new QTimeLine(1000, this);
		texFader->start();
	}

	// Draw the real texture for this image
	float ad_lum = (luminance>0) ? qMin(1.0f, core->getSkyDrawer()->adaptSkyObjectLuminanceScaled(luminance)) : 1.f;
	// Smooth wide-FOV attenuation: keep wide Milky Way vistas serene (down to 0.40 at >=65° FOV)
	// and restore 100% full DSO richness when zooming in (<=18° FOV).
	const float fovDeg = static_cast<float>(sPainter.getProjector()->getFov());
	const float wideT = qBound(0.f, (fovDeg - 18.f) / 47.f, 1.f);
	const float smoothWide = wideT * wideT * (3.f - 2.f * wideT);
	const float wideFovGain = 1.f - 0.60f * smoothWide;
	Vec4f color;
	if (normalAlphaBlend)
	{
		// Dark nebulae occlude the background via baked dust alpha rather than emitting light.
		// Anchor night-sky visibility to a 13.0 mag/arcmin^2 reference so faint-catalogued dust
		// lanes (e.g. Barnard 72, maxBrightness=15.5) stay crisp at night while still fading to 0 in daytime.
		const float darkRefLum = core->getSkyDrawer()->surfaceBrightnessToLuminance(13.0f);
		const float darkVis = qBound(0.f, core->getSkyDrawer()->adaptSkyObjectLuminanceScaled(qMax(luminance, darkRefLum)), 1.f);
		const float darkWideGain = 1.f - 0.50f * smoothWide;
		sPainter.setBlending(true, GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
		color.set(1.f, 1.f, 1.f, darkVis * darkWideGain * static_cast<float>(texFader->currentValue()));
	}
	else if (alphaBlend || texFader->state()==QTimeLine::Running)
	{
		const float effLum = ad_lum * wideFovGain;
		if (!alphaBlend)
			sPainter.setBlending(true); // Normal transparency mode
		else
			sPainter.setBlending(true, GL_ONE, GL_ONE); // additive blending
		color.set(effLum, effLum, effLum, static_cast<float>(texFader->currentValue()));
	}
	else
	{
		const float effLum = ad_lum * wideFovGain;
		sPainter.setBlending(false);
		color.set(effLum, effLum, effLum, 1.f);
	}

	const bool withExtinction=(getFrameType()!=StelCore::FrameAltAz && core->getSkyDrawer()->getFlagHasAtmosphere() && core->getSkyDrawer()->getVisualExtinction().getExtinctionCoefficient()>=0.01f);

	for (const auto& poly : std::as_const(skyConvexPolygons))
	{
		// Not sure: Are all skyConvexPolygons in J2000 frame? This would also simplify code below...
		// No, by scripting we can have other frames!
		//Q_ASSERT(getFrameType() == StelCore::FrameJ2000);

		Vec4f extinctedColor = color;
		if (withExtinction)
		{
			Vec3d bary= poly->getPointInside(); // This is a "frame" vector that points "somewhere" in the first triangle.

			// 2017-03: we need a definite J2000 vector:
			Vec3d baryJ2000;
			double lng, lat, ra, dec; // aux. values for coordinate transformations
			double eclJ2000, eclJDE;
			//qDebug() << "Frame: " << getFrameType();
			switch (getFrameType()) // all possible but AzAlt!
			{
				case StelCore::FrameJ2000:
					baryJ2000=bary;
					break;
				case	StelCore::FrameEquinoxEqu:
					baryJ2000=core->equinoxEquToJ2000(bary, StelCore::RefractionOff);
					break;
				case	StelCore::FrameObservercentricEclipticJ2000:
					// For the ecliptic cases, apply clumsy trafos from StelUtil!
					eclJ2000=GETSTELMODULE(SolarSystem)->getEarth()->getRotObliquity(2451545.0);
					StelUtils::rectToSphe(&lng, &lat, bary);
					StelUtils::eclToEqu(lng, lat, eclJ2000, &ra, &dec);
					StelUtils::spheToRect(ra, dec, baryJ2000);
					break;
				case	StelCore::FrameObservercentricEclipticOfDate:
					// Trafo to eqDate, then as above.
					eclJDE = GETSTELMODULE(SolarSystem)->getEarth()->getRotObliquity(core->getJDE());
					StelUtils::rectToSphe(&lng, &lat, bary);
					StelUtils::eclToEqu(lng, lat, eclJDE, &ra, &dec); // convert to Equatorial/equinox of date
					StelUtils::spheToRect(ra, dec, bary);
					baryJ2000=core->equinoxEquToJ2000(bary, StelCore::RefractionOff);
					break;
				case	StelCore::FrameGalactic:
					baryJ2000=core->galacticToJ2000(bary);
					break;
				case	StelCore::FrameSupergalactic:
					baryJ2000=core->supergalacticToJ2000(bary);
					break;
				default:
					Q_ASSERT(0);
					qDebug() << "StelSkyImageTile: unknown FrameType. Assume J2000.";
					baryJ2000=bary;
			}
			Vec3d altAz = core->j2000ToAltAz(baryJ2000, StelCore::RefractionOff);
			float extinctionMagnitude=0.0f;
			altAz.normalize();
			core->getSkyDrawer()->getVisualExtinction().forward(altAz, &extinctionMagnitude);
			// compute a simple factor from magnitude loss.
			float extinctionFactor=std::pow(0.4f , extinctionMagnitude); // drop of one magnitude: factor 2.5 or 40%
			if (normalAlphaBlend)
			{
				extinctedColor[3]*=fabs(extinctionFactor);
			}
			else
			{
				extinctedColor[0]*=fabs(extinctionFactor);
				extinctedColor[1]*=fabs(extinctionFactor);
				extinctedColor[2]*=fabs(extinctionFactor);
			}
		}
		sPainter.setColor(extinctedColor);
		sPainter.drawSphericalRegion(poly.data(), StelPainter::SphericalPolygonDrawModeTextureFill, Q_NULLPTR, true, 5., vel);
	}

#ifdef DEBUG_STELSKYIMAGE_TILE
	if (debugFont==Q_NULLPTR)
	{
		debugFont = &StelApp::getInstance().getFontManager().getStandardFont(StelApp::getInstance().getLocaleMgr().getSkyLanguage(), 12);
	}
	color.set(1.0,0.5,0.5,1.0);
	for (const auto& poly : skyConvexPolygons)
	{
		Vec3d win;
		Vec3d bary = poly->getPointInside();
		sPainter.getProjector()->project(bary,win);
		sPainter.drawText(debugFont, win[0], win[1], getAbsoluteImageURI());
		sPainter.enableTexture2d(false);
		sPainter.drawSphericalRegion(poly.get(), StelPainter::SphericalPolygonDrawModeBoundary, &color);
		sPainter.enableTexture2d(true);
	}
#endif

	return true;
}

// Return true if the tile is fully loaded and can be displayed
bool StelSkyImageTile::isReadyToDisplay() const
{
	return tex && tex->canBind();
}

void StelSkyImageTile::collectTextureStatus(QStringList& ready, QStringList& loading,
												QStringList& notStarted, QStringList& errors,
												bool viewportOnly) const
{
	if (!absoluteImageURI.isEmpty() && (!viewportOnly || viewportCandidate))
	{
		const QString name = QFileInfo(absoluteImageURI).fileName();
		if (errorOccured || (tex && tex->hasError()))
			errors.append(name);
		else if (isReadyToDisplay())
			ready.append(name);
		else if (tex && tex->isLoading())
			loading.append(name);
		else
			notStarted.append(name);
	}

	for (QObject* child : children())
	{
		if (const auto* tile = qobject_cast<const StelSkyImageTile*>(child))
			tile->collectTextureStatus(ready, loading, notStarted, errors, viewportOnly);
	}
}

void StelSkyImageTile::resetViewportCandidates()
{
	viewportCandidate = false;
	for (QObject* child : children())
	{
		if (auto* tile = qobject_cast<StelSkyImageTile*>(child))
			tile->resetViewportCandidates();
	}
}

int StelSkyImageTile::retryFailedTextures(bool viewportOnly)
{
	int retried = 0;
	if ((!viewportOnly || viewportCandidate) && tex && tex->hasError())
	{
		tex.clear();
		textureRetryCount = 0;
		nextTextureRetryTime = 0.0;
		++retried;
	}
	for (QObject* child : children())
	{
		if (auto* tile = qobject_cast<StelSkyImageTile*>(child))
			retried += tile->retryFailedTextures(viewportOnly);
	}
	return retried;
}

// Load the tile from a valid QVariantMap
void StelSkyImageTile::loadFromQVariantMap(const QVariantMap& map)
{
	if (map.contains("imageCredits"))
	{
		QVariantMap dsCredits = map.value("imageCredits").toMap();
		dataSetCredits.shortCredits = dsCredits.value("short").toString();
		dataSetCredits.fullCredits = dsCredits.value("full").toString();
		dataSetCredits.infoURL = dsCredits.value("infoUrl").toString();
	}
	if (map.contains("serverCredits"))
	{
		QVariantMap sCredits = map.value("serverCredits").toMap();
		serverCredits.shortCredits = sCredits.value("short").toString();
		serverCredits.fullCredits = sCredits.value("full").toString();
		serverCredits.infoURL = sCredits.value("infoUrl").toString();
	}
	if (map.contains("description"))
	{
		htmlDescription = map.value("description").toString();
		if (parent()==Q_NULLPTR)
		{
			htmlDescription+= "<h3>URL: "+constructorUrl+"</h3>";
		}
	}
	else
	{
		if (parent()==Q_NULLPTR)
		{
			htmlDescription= "<h3>URL: "+constructorUrl+"</h3>";
		}
	}

	shortName = map.value("shortName").toString();
	if (shortName.isEmpty())
		shortName = "no name";
	bool ok=false;
	if (!map.contains("minResolution"))
		throw std::runtime_error(qPrintable(QString("minResolution is mandatory")));
	minResolution = map.value("minResolution").toFloat(&ok);
	if (!ok)
	{
		throw std::runtime_error(qPrintable(QString("minResolution expects a double value, found: \"%1\"").arg(map.value("minResolution").toString())));
	}

	if (map.contains("luminance"))
	{
		luminance = map.value("luminance").toFloat(&ok);
		if (!ok)
			throw std::runtime_error("luminance expects a float value");
		qWarning() << "luminance in preview JSON files is deprecated. Replace with maxBrightness.";
	}

	if (map.contains("maxBrightness"))
	{
		// maxBrightness is the maximum nebula brightness in Vmag/arcmin^2
		luminance = map.value("maxBrightness").toFloat(&ok);
		if (!ok)
			throw std::runtime_error("maxBrightness expects a float value");
		luminance = StelApp::getInstance().getCore()->getSkyDrawer()->surfaceBrightnessToLuminance(luminance);
	}

	if (map.contains("alphaBlend"))
	{
		alphaBlend = map.value("alphaBlend").toBool();
	}

	if (map.contains("normalAlphaBlend"))
	{
		normalAlphaBlend = map.value("normalAlphaBlend").toBool();
	}

	// Load the convex polygons (if any)
	QVariantList polyList = map.value("skyConvexPolygons").toList();
	if (polyList.empty())
		polyList = map.value("worldCoords").toList();
	else
		qWarning() << "skyConvexPolygons in preview JSON files is deprecated. Replace with worldCoords.";

	// Load the matching textures positions (if any)
	QVariantList texCoordList = map.value("textureCoords").toList();
	if (!texCoordList.isEmpty() && polyList.size()!=texCoordList.size())
			throw std::runtime_error("the number of convex polygons does not match the number of texture space polygon");

	for (int i=0;i<polyList.size();++i)
	{
		const QVariant& polyRaDec = polyList.at(i);
		QVector<Vec3d> vertices;
		const QList<QVariant> polyRaDecList=polyRaDec.toList();
		for (const auto& vRaDec : polyRaDecList)
		{
			const QVariantList vl = vRaDec.toList();
			Vec3d v;
			StelUtils::spheToRect(vl.at(0).toFloat(&ok)*M_PI_180f, vl.at(1).toFloat(&ok)*M_PI_180f, v);
			if (!ok)
				throw std::runtime_error("wrong Ra and Dec, expect a double value");
			vertices.append(v);
		}
		Q_ASSERT(vertices.size()==4);

		if (!texCoordList.isEmpty())
		{
			const QVariant& polyXY = texCoordList.at(i);
			QVector<Vec2f> texCoords;
			const QList<QVariant> polyXYlist=polyXY.toList();
			for (const auto& vXY : polyXYlist)
			{
				const QVariantList vl = vXY.toList();
				texCoords.append(Vec2f(vl.at(0).toFloat(&ok), vl.at(1).toFloat(&ok)));
				if (!ok)
					throw std::runtime_error("wrong X and Y, expect a double value");
			}
			Q_ASSERT(texCoords.size()==4);

			SphericalTexturedConvexPolygon* pol = new SphericalTexturedConvexPolygon(vertices, texCoords);
			Q_ASSERT(pol->checkValid());
			skyConvexPolygons.append(SphericalRegionP(pol));
		}
		else
		{
			SphericalConvexPolygon* pol = new SphericalConvexPolygon(vertices);
			Q_ASSERT(pol->checkValid());
			skyConvexPolygons.append(SphericalRegionP(pol));
		}
	}

	if (map.contains("imageUrl"))
	{
		QString imageUrl = map.value("imageUrl").toString();
		if (baseUrl.startsWith("http", Qt::CaseInsensitive))
		{
			absoluteImageURI = baseUrl+imageUrl;
		}
		else
		{
			absoluteImageURI = StelFileMgr::findFile(baseUrl+imageUrl);
			if (absoluteImageURI.isEmpty())
			{
				// Maybe the user meant a file in stellarium local files
				absoluteImageURI = imageUrl;
				if (imageUrl == QLatin1String("m31.png") || imageUrl == QLatin1String("n2244.png"))
					qWarning() << "[dso-textures] target image is not in the data root:" << imageUrl;
			}
			else if (imageUrl == QLatin1String("m31.png") || imageUrl == QLatin1String("n2244.png"))
				qInfo() << "[dso-textures] target image resolved:" << imageUrl << absoluteImageURI;
		}
	}
	else
		noTexture = true;

	birthJD = map.value("birthJD", -1e10).toDouble();

	// This is a list of URLs to the child tiles or a list of already loaded map containing child information
	// (in this later case, the StelSkyImageTile objects will be created later)
	subTilesUrls = map.value("subTiles").toList();
	for (auto& variant : subTilesUrls)
	{
#if QT_VERSION >= QT_VERSION_CHECK(6, 0, 0)
		if (variant.metaType() == QMetaType(QMetaType::QVariantMap))
#else
		if (variant.type() == QVariant::Map)
#endif
		{
			// Check if the JSON object is a reference, i.e. if it contains a $ref key
			QVariantMap m = variant.toMap();
			if (m.size()==1 && m.contains("$ref"))
			{
				variant = QString(m["$ref"].toString());
			}
		}
	}
// 	if (subTilesUrls.size()>10)
// 	{
// 		qWarning() << "Large tiles number for " << shortName << ": " << subTilesUrls.size();
// 	}

	withAberration = map.value("withAberration", true).toBool();
}

// Convert the image information to a map following the JSON structure.
QVariantMap StelSkyImageTile::toQVariantMap() const
{
	QVariantMap res;

	// Image credits
	QVariantMap imCredits;
	if (!dataSetCredits.shortCredits.isEmpty())
		imCredits["short"]=dataSetCredits.shortCredits;
	if (!dataSetCredits.fullCredits.isEmpty())
		imCredits["full"]=dataSetCredits.fullCredits;
	if (!dataSetCredits.infoURL.isEmpty())
		imCredits["infoUrl"]=dataSetCredits.infoURL;
	if (!imCredits.empty())
		res["imageCredits"]=imCredits;

	// Server credits
	QVariantMap serCredits;
	if (!serverCredits.shortCredits.isEmpty())
		imCredits["short"]=serverCredits.shortCredits;
	if (!serverCredits.fullCredits.isEmpty())
		imCredits["full"]=serverCredits.fullCredits;
	if (!serverCredits.infoURL.isEmpty())
		imCredits["infoUrl"]=serverCredits.infoURL;
	if (!serCredits.empty())
		res["serverCredits"]=serCredits;

	// Misc
	if (!shortName.isEmpty())
		res["shortName"] = shortName;
	if (minResolution>0)
		res["minResolution"]=minResolution;
	if (luminance>0)
		res["maxBrightness"]=StelApp::getInstance().getCore()->getSkyDrawer()->luminanceToSurfacebrightness(luminance);
	if (alphaBlend)
		res["alphaBlend"]=true;
	if (normalAlphaBlend)
		res["normalAlphaBlend"]=true;
	if (noTexture==false)
		res["imageUrl"]=absoluteImageURI;
	if (birthJD>-1e10)
		res["birthJD"]=birthJD;
	res["withAberration"] = withAberration;

	// Polygons
	// TODO

	// textures positions
	// TODO

	if (!subTilesUrls.empty())
	{
		res["subTiles"] = subTilesUrls;
	}

	return res;
}
