/*
 * Stellarium
 * Copyright (C) 2003 Fabien Chereau
 * Copyright (C) 2011 Bogdan Marinov
 * Copyright (C) 2014-17 Georg Zotti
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

#include "Landscape.hpp"
#include "MistTerrain.hpp"
#include "OhosStartupChoreography.hpp"
#include "StelApp.hpp"
#include "StelSRGB.hpp"
#include "StelTextureMgr.hpp"
#include "StelFileMgr.hpp"
#include "StelLocation.hpp"
#include "StelLocationMgr.hpp"
#include "StelCore.hpp"
#include "StelPainter.hpp"
#include "StelLocaleMgr.hpp"
#include "LandscapeMgr.hpp"
#include "StelModuleMgr.hpp"

#include <QDebug>
#include <QSettings>
#include <QVarLengthArray>
#include <QFile>
#include <QDir>
#include <QtAlgorithms>
#include <QOpenGLBuffer>
#include <QRegularExpression>
#include <QOpenGLShaderProgram>
#include <QOpenGLVertexArrayObject>
#include <QOpenGLTexture>
#include <QOpenGLFramebufferObject>
#include <QOpenGLExtraFunctions>
#include <QElapsedTimer>

namespace
{
constexpr int FS_QUAD_COORDS_PER_VERTEX = 2;
constexpr int SKY_VERTEX_ATTRIB_INDEX = 0;
}

Landscape::Landscape(float _radius)
	: radius(static_cast<double>(_radius))
	, id("uninitialized")
	, minBrightness(-1.)
	, landscapeBrightness(1.)
	, lightScapeBrightness(0.)
	, validLandscape(false)
	, rows(20)
	, cols(40)
	, angleRotateZ(0.)
	, angleRotateZOffset(0.)
	, sinMinAltitudeLimit(-0.035) //sin(-2 degrees))
	, defaultFogSetting(-1)
	, defaultExtinctionCoefficient(-1.)
	, defaultTemperature(-1000.)
	, defaultPressure(-2.)
	, horizonPolygon(nullptr)
	, memorySize(sizeof(Landscape))
	, multisamplingEnabled_(StelApp::getInstance().getSettings()->value("video/multisampling", 0).toUInt() != 0)
{
}

Landscape::~Landscape()
{}

void Landscape::initGL()
{
	vbo.reset(new QOpenGLBuffer(QOpenGLBuffer::VertexBuffer));
	vbo->create();
	vbo->bind();
	const GLfloat vertices[]=
	{
		// full screen quad
		-1, -1,
		 1, -1,
		-1,  1,
		 1,  1,
	};
	auto& gl = *QOpenGLContext::currentContext()->functions();
	gl.glBufferData(GL_ARRAY_BUFFER, sizeof vertices, vertices, GL_STATIC_DRAW);
	vbo->release();

	vao.reset(new QOpenGLVertexArrayObject);
	vao->create();
	bindVAO();
	setupCurrentVAO();
	releaseVAO();

	initialized = true;
}

void Landscape::setupCurrentVAO()
{
	auto& gl = *QOpenGLContext::currentContext()->functions();
	vbo->bind();
	gl.glVertexAttribPointer(0, FS_QUAD_COORDS_PER_VERTEX, GL_FLOAT, false, 0, 0);
	vbo->release();
	gl.glEnableVertexAttribArray(SKY_VERTEX_ATTRIB_INDEX);
}

void Landscape::bindVAO()
{
	if(vao->isCreated())
		vao->bind();
	else
		setupCurrentVAO();
}

void Landscape::releaseVAO()
{
	if(vao->isCreated())
	{
		vao->release();
	}
	else
	{
		auto& gl = *QOpenGLContext::currentContext()->functions();
		gl.glDisableVertexAttribArray(SKY_VERTEX_ATTRIB_INDEX);
	}
}

// Load attributes common to all landscapes
void Landscape::loadCommon(const QSettings& landscapeIni, const QString& landscapeId)
{
	static const QRegularExpression spaceRe("\\\\n\\s*\\\\n");
	id = landscapeId;
	name = landscapeIni.value("landscape/name").toString();
	author = landscapeIni.value("landscape/author").toString();
	description = landscapeIni.value("landscape/description").toString();
	description = description.replace(spaceRe, "<br />");
	description = description.replace("\\n", " ");
	if (name.isEmpty())
	{
		qWarning() << "No valid landscape definition (no name) found for landscape ID "
			<< landscapeId << ". No landscape in use." << StelUtils::getEndLineChar();
		validLandscape = false;
		return;
	}
	else
	{
		validLandscape = true;
	}

	// Optional data
	rows = landscapeIni.value("landscape/tesselate_rows", 20).toUInt();
	cols = landscapeIni.value("landscape/tesselate_cols", 40).toUInt();

	if (landscapeIni.childGroups().contains("location"))
	{
		location.planetName = landscapeIni.value("location/planet", "Earth").toString();
		// Tolerate decimal values in .ini file, but round to nearest integer
		location.altitude = qRound(landscapeIni.value("location/altitude", 0.).toDouble());
		location.setLatitude(static_cast<float>(StelUtils::getDecAngle(landscapeIni.value("location/latitude", 0.).toString())*M_180_PI));
		location.setLongitude(static_cast<float>(StelUtils::getDecAngle(landscapeIni.value("location/longitude", 0.).toString())*M_180_PI));
		if (landscapeIni.contains("location/country"))
			location.region = StelLocationMgr::pickRegionFromCountry(landscapeIni.value("location/country").toString());
		if (landscapeIni.contains("location/state"))
			location.state = landscapeIni.value("location/state").toString();
		location.name = landscapeIni.value("location/name", name).toString();
		location.landscapeKey = name;

		QString tzString=landscapeIni.value("location/timezone", "").toString();
		if (!tzString.isEmpty())
			location.ianaTimeZone=StelLocationMgr::sanitizeTimezoneStringFromLocationDB(tzString);

		int defaultBortleIndex = landscapeIni.value("location/light_pollution", -1).toInt();
		if (defaultBortleIndex<=0) defaultBortleIndex=-1; // neg. values in ini file signal "no change".
		if (defaultBortleIndex>9) defaultBortleIndex=9; // correct bad values.
		const auto lum = landscapeIni.value("location/light_pollution_luminance");
		if (lum.isValid())
		{
			defaultLightPollutionLuminance = lum;

			if (defaultBortleIndex>=0)
			{
				qWarning() << "Landscape light pollution is specified both as luminance and as Bortle "
				              "scale index. Only one value should be specified, preferably luminance.";
			}
		}
		else if (defaultBortleIndex>=0)
			defaultLightPollutionLuminance = StelCore::bortleScaleIndexToLuminance(defaultBortleIndex);

		defaultFogSetting = landscapeIni.value("location/display_fog", -1).toInt();
		defaultExtinctionCoefficient = landscapeIni.value("location/atmospheric_extinction_coefficient", -1.0).toDouble();
		defaultTemperature = landscapeIni.value("location/atmospheric_temperature", -1000.0).toDouble();
		defaultPressure = landscapeIni.value("location/atmospheric_pressure", -2.0).toDouble(); // -2=no change! [-1=computeFromAltitude]

		location.role='X';
		if (location.getLongitude() == 0. || location.getLatitude() == 0.)
			qWarning() << "Longitude or latitude for landscape are zero. Intended?";
	}

	// Set minimal brightness for landscape
	minBrightness = landscapeIni.value("landscape/minimal_brightness", -1.0f).toFloat();

	// set a minimal altitude which the landscape covers. (new in 0.14)
	// This is to allow landscapes with "holes" in the ground (space station?) (Bug lp:1469407)
	sinMinAltitudeLimit = std::sin(M_PI_180 * landscapeIni.value("landscape/minimal_altitude", -2.0).toDouble());

	// This is now optional for all classes, for mixing with a photo horizon:
	// they may have different offsets, like a south-centered pano and a grid-aligned polygon.
	// In case they are aligned, we can use one value angle_rotatez, or define the polygon rotation individually.
	if (landscapeIni.contains("landscape/polygonal_horizon_list"))
	{
		createPolygonalHorizon(
					StelFileMgr::findFile("landscapes/" + landscapeId + "/" +
							       landscapeIni.value("landscape/polygonal_horizon_list").toString()),
					landscapeIni.value("landscape/polygonal_angle_rotatez", 0.f).toFloat(),
					landscapeIni.value("landscape/polygonal_horizon_list_mode", "azDeg_altDeg").toString()
					);
	}
	loadLabels(landscapeId);
}

void Landscape::createPolygonalHorizon(const QString& lineFileName, const float polyAngleRotateZ, const QString &listMode)
{
	// qDebug() << _name << " " << _fullpath << " " << _lineFileName ;

	const QStringList horizonModeList = { "azDeg_altDeg", "azDeg_zdDeg", "azRad_altRad",
					      "azRad_zdRad", "azGrad_zdGrad", "azGrad_zdGrad"};
	const horizonListMode coordMode=static_cast<horizonListMode>(horizonModeList.indexOf(listMode));

	QVector<Vec3d> horiPoints(0);
	QFile file(lineFileName);

	if (!file.open(QIODevice::ReadOnly | QIODevice::Text))
	{
		qWarning() << "Landscape Horizon line data file" << QDir::toNativeSeparators(lineFileName) << "not found.";
		return;
	}
	static const QRegularExpression emptyLine("^\\s*$");
	static const QRegularExpression spaceRe("\\s+");
	QTextStream in(&file);
	while (!in.atEnd())
	{
		// Build list of vertices. The checks can certainly become more robust.
		QString line = in.readLine();
		if (line.length()==0) continue;
		if (emptyLine.match(line).hasMatch()) continue;
		if (line.at(0)=='#') continue; // skip comment lines.
		const QStringList list = line.trimmed().split(spaceRe);
		if (list.count() < 2)
		{
			qWarning() << "Landscape polygon file" << QDir::toNativeSeparators(lineFileName)
				   << "has bad line:" << line << "with" << list.count() << "elements";
			continue;
		}
		//if (list.count() > 2) // use first two elements but give warning.
		//{
		//	qWarning() << "Landscape polygon file" << QDir::toNativeSeparators(lineFileName) << "has excessive elements in line:" << line << " (" << list.count() << ", not 2 elements)";
		//}
		Vec3d point;
		//qDebug() << "Creating point for az=" << list.at(0) << " alt/zd=" << list.at(1);
		float az = 0.f, alt = 0.f;

		switch (coordMode)
		{
			case azDeg_altDeg:
				az=(180.0f - polyAngleRotateZ - list.at(0).toFloat())*M_PI_180f;
				alt=list.at(1).toFloat()*M_PI_180f;
				break;
			case azDeg_zdDeg:
				az=(180.0f - polyAngleRotateZ - list.at(0).toFloat())*M_PI_180f;
				alt=(90.0f-list.at(1).toFloat())*M_PI_180f;
				break;
			case azRad_altRad:
				az=(M_PIf - polyAngleRotateZ*M_PI_180f - list.at(0).toFloat());
				alt=list.at(1).toFloat();
				break;
			case azRad_zdRad:
				az=(M_PIf - polyAngleRotateZ*M_PI_180f - list.at(0).toFloat());
				alt=M_PI_2f-list.at(1).toFloat();
				break;
			case azGrad_altGrad:
				az=(200.0f  - list.at(0).toFloat())*M_PIf/200.f    - polyAngleRotateZ*M_PI_180f;
				alt=list.at(1).toFloat()*M_PIf/200.f;
				break;
			case azGrad_zdGrad:
				az=(200.0f  - list.at(0).toFloat())*M_PIf/200.f    - polyAngleRotateZ*M_PI_180f;
				alt=(100.0f-list.at(1).toFloat())*M_PIf/200.f;
				break;
			case invalid:
				qWarning() << "invalid polygonal_horizon_list_mode while reading horizon line.";
				return;
		}

		StelUtils::spheToRect(az, alt, point);
		if (horiPoints.isEmpty() || horiPoints.last() != point)
			horiPoints.append(point);
	}
	file.close();
	//horiPoints.append(horiPoints.at(0)); // close loop? Apparently not necessary.

	//qDebug() << "created horiPoints with " << horiPoints.count() << "points:";
	//for (int i=0; i<horiPoints.count(); ++i)
	//	qDebug() << horiPoints.at(i)[0] << "/" << horiPoints.at(i)[1] << "/" << horiPoints.at(i)[2] ;
	AllSkySphericalRegion allskyRegion;
	SphericalPolygon aboveHorizonPolygon(horiPoints);
	horizonPolygon = allskyRegion.getSubtraction(aboveHorizonPolygon);

	// If this now contains the zenith, invert the solution:
	if (horizonPolygon->contains(Vec3d(0.,0.,1.)))
	{
		//qDebug() << "Must invert polygon vector!";
		std::reverse(horiPoints.begin(), horiPoints.end());
		AllSkySphericalRegion allskyRegion;
		SphericalPolygon aboveHorizonPolygon(horiPoints);
		horizonPolygon = allskyRegion.getSubtraction(aboveHorizonPolygon);
		AllSkySphericalRegion allskyRegion2;
		horizonPolygon = allskyRegion2.getSubtraction(horizonPolygon);
	}
}

void Landscape::drawHorizonLine(StelCore* core, StelPainter& painter)
{
	if (!horizonPolygon || horizonPolygonLineThickness<1 )
		return;

	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);
	transfo->combine(Mat4d::zrotation(static_cast<double>(-angleRotateZOffset)));
	const StelProjectorP prj = core->getProjection(transfo);
	painter.setProjector(prj);
	painter.setLineSmooth(true);
	painter.setBlending(true);
	painter.setColor(horizonPolygonLineColor, landFader.getInterstate());
	const float lineWidth=painter.getLineWidth();
	const float ppx = static_cast<float>(prj->getDevicePixelsPerPixel());
	painter.setLineWidth(horizonPolygonLineThickness*ppx);
	painter.drawSphericalRegion(horizonPolygon.data(), StelPainter::SphericalPolygonDrawModeBoundary);
	painter.setLineWidth(lineWidth);
	painter.setLineSmooth(false);
}

const QString Landscape::getTexturePath(const QString& basename, const QString& landscapeId)
{
	// look in the landscape directory first, and if not found default to global textures directory
	QString path = StelFileMgr::findFile("landscapes/" + landscapeId + "/" + basename);
	if (path.isEmpty())
		path = StelFileMgr::findFile("textures/" + basename);
	if (path.isEmpty())
		qWarning().noquote() << "Landscape" << landscapeId << ": File" << basename << "does not exist.";
	return path;
}

// find optional file and fill landscapeLabels list.
void Landscape::loadLabels(const QString& landscapeId)
{
	// in case we have labels and this is called for a retranslation, clean list first.
	landscapeLabels.clear();

	QString lang, descFileName, locLabelFileName, engLabelFileName;

	lang = StelApp::getInstance().getLocaleMgr().getAppLanguage();
	locLabelFileName = StelFileMgr::findFile("landscapes/" + landscapeId,
						 StelFileMgr::Directory) + "/gazetteer." + lang + ".utf8";
	engLabelFileName = StelFileMgr::findFile("landscapes/" + landscapeId,
						 StelFileMgr::Directory) + "/gazetteer.en.utf8";

	// Check the file with full name of locale
	if (!QFileInfo::exists(locLabelFileName))
	{
		// File not found. What about short name of locale?
		lang = lang.split("_").at(0);
		locLabelFileName = StelFileMgr::findFile("landscapes/" + landscapeId,
							 StelFileMgr::Directory) + "/gazetteer." + lang + ".utf8";
	}

	// Get localized or at least English description for landscape
	if (QFileInfo::exists(locLabelFileName))
		descFileName = locLabelFileName;
	else if (QFileInfo::exists(engLabelFileName))
		descFileName = engLabelFileName;
	else
		return;

	// We have found some file now.
	QFile file(descFileName);
	if(file.open(QIODevice::ReadOnly | QIODevice::Text))
	{
		QTextStream in(&file);
#if (QT_VERSION>=QT_VERSION_CHECK(6,0,0))
		in.setEncoding(QStringConverter::Utf8);
#else
		in.setCodec("UTF-8");
#endif
		while (!in.atEnd())
		{
			QString line=in.readLine();

			// Skip comments and all-empty lines (space allowed and ignored)
			if (line.startsWith('#') || line.trimmed().isEmpty() )
				continue;
			// Read entries, construct vectors, put in list.
			const QStringList parts=line.split('|');
			if (parts.count() != 5)
			{
				qWarning() << "Invalid line in landscape gazetteer" << descFileName << ":" << line;
				continue;
			}
			LandscapeLabel newLabel;
			newLabel.name=parts.at(4).trimmed();
			StelUtils::spheToRect((180.0f-parts.at(0).toFloat()) *M_PI_180f,
					      parts.at(1).toFloat()*M_PI_180f, newLabel.featurePoint);
			StelUtils::spheToRect((180.0f-parts.at(0).toFloat() - parts.at(3).toFloat())*M_PI_180f,
					      (parts.at(1).toFloat() + parts.at(2).toFloat())*M_PI_180f, newLabel.labelPoint);
			newLabel.isLabelAboveFeature=(parts.at(2).toFloat() >= 0);
			landscapeLabels.append(newLabel);
		}
		file.close();
	}
}

void Landscape::drawLabels(StelCore* core, StelPainter *painter)
{
	if (landscapeLabels.length()==0) // no labels
		return;
	if (labelFader.getInterstate() < 0.0001f) // switched off
		return;

	// We must reset painter to pure altaz coordinates without pano-based rotation
	const StelProjectorP prj = core->getProjection(StelCore::FrameAltAz, StelCore::RefractionOff);
	const float ppx = static_cast<float>(core->getCurrentStelProjectorParams().devicePixelsPerPixel);
	painter->setProjector(prj);
	QFont font=QGuiApplication::font();
	font.setPixelSize(fontSize);
	painter->setFont(font);
	QFontMetrics fm(font);
	painter->setColor(labelColor, labelFader.getInterstate()*landFader.getInterstate());

	painter->setBlending(true);
	painter->setLineSmooth(true);

	for (int i = 0; i < landscapeLabels.size(); ++i)
	{
		int textWidth=ppx*fm.boundingRect(landscapeLabels.at(i).name).width();
		int textHeight=ppx*fm.boundingRect(landscapeLabels.at(i).name).height();
		// in case of gravityLabels, we cannot shift-adjust centered placename, sorry!
		if (prj->getFlagGravityLabels())
		{
			painter->drawText(landscapeLabels.at(i).labelPoint, landscapeLabels.at(i).name, 0, 0, 0, false);
		}
		else if (labelAngle>0)
		{
			if (landscapeLabels.at(i).isLabelAboveFeature)
			{
				painter->drawText(landscapeLabels.at(i).labelPoint, landscapeLabels.at(i).name, labelAngle, 0.5f*fontSize*sinf(labelAngle*M_PI_180f),
					  -0.5f*fontSize*sinf(labelAngle*M_PI_180f), true);
			}
			else
			{
				painter->drawText(landscapeLabels.at(i).labelPoint, landscapeLabels.at(i).name, labelAngle, -0.5f*fontSize*sinf(labelAngle*M_PI_180f)-textWidth,
					  -0.5f*fontSize*sinf(labelAngle*M_PI_180f), true);
			}
		}
		else
		{
			if (landscapeLabels.at(i).isLabelAboveFeature)
			{
				painter->drawText(landscapeLabels.at(i).labelPoint, landscapeLabels.at(i).name, 0, -textWidth/2, 2, true);
			}
			else
			{
				painter->drawText(landscapeLabels.at(i).labelPoint, landscapeLabels.at(i).name, 0, -textWidth/2, -2-textHeight/2, true);
			}
		}
		painter->drawGreatCircleArc(landscapeLabels.at(i).featurePoint, landscapeLabels.at(i).labelPoint, nullptr);
	}

	painter->setLineSmooth(false);
	painter->setBlending(false);
}

LandscapeOldStyle::LandscapeOldStyle(float _radius)
	: Landscape(_radius)
	, sideTexs(nullptr)
	, nbSideTexs(0)
	, nbSide(0)
	, sides(nullptr)
	, nbDecorRepeat(0)
	, fogAltAngle(0.)
	, fogAngleShift(0.)
	, decorAltAngle(0.)
	, decorAngleShift(0.)
	, groundAngleShift(0.)
	, groundAngleRotateZ(0.)
	, drawGroundFirst(false)
	, tanMode(false)
	, calibrated(false)  // start with just the known entries.
	, shaderVars()

{
	memorySize=sizeof(LandscapeOldStyle);
}

LandscapeOldStyle::~LandscapeOldStyle()
{
	if (sideTexs)
	{
		delete [] sideTexs;
		sideTexs = nullptr;
	}

	if (sides) delete [] sides;
	if (!sidesImages.isEmpty())
	{
		qDeleteAll(sidesImages);
		sidesImages.clear();
	}
	landscapeLabels.clear();
}

struct LandscapeMistResources
{
	MistTerrain::Mesh mesh;
	MistTerrain::ViewWorkspace viewWorkspace;
	std::vector<double> viewSignature;
	std::unique_ptr<QOpenGLBuffer> vertices;
	std::unique_ptr<QOpenGLBuffer> indices;
	std::unique_ptr<QOpenGLVertexArrayObject> meshVao;
	std::unique_ptr<QOpenGLTexture> noise;
	std::unique_ptr<QOpenGLFramebufferObject> target;
	std::unique_ptr<QOpenGLFramebufferObject> resolved;
	std::unique_ptr<QOpenGLShaderProgram> surfaceProgram;
	QElapsedTimer clock;
	double portal = 1.;
	double flow = 0.;
	bool portalInitialized = false;
	int indexCount = 0;
	int indexCapacity = 0;
	int samples = 0;
	bool reportedViewCost = false;
};

struct MistGLState
{
	QOpenGLExtraFunctions& gl;
	GLint drawFramebuffer, readFramebuffer, viewport[4], program, vertexArray, arrayBuffer, renderbuffer;
	GLint activeTexture, texture, depthFunction, sourceRgb, destinationRgb, sourceAlpha, destinationAlpha, equationRgb, equationAlpha;
	GLfloat clearColor[4], clearDepth;
	GLboolean depthMask, colorMask[4], blend, depth, cull, scissor, stencil, polygonOffset;

	explicit MistGLState(QOpenGLExtraFunctions& functions) : gl(functions)
	{
		gl.glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &drawFramebuffer);
		gl.glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &readFramebuffer);
		gl.glGetIntegerv(GL_VIEWPORT, viewport);
		gl.glGetIntegerv(GL_CURRENT_PROGRAM, &program);
		gl.glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &vertexArray);
		gl.glGetIntegerv(GL_ARRAY_BUFFER_BINDING, &arrayBuffer);
		gl.glGetIntegerv(GL_RENDERBUFFER_BINDING, &renderbuffer);
		gl.glGetIntegerv(GL_ACTIVE_TEXTURE, &activeTexture);
		gl.glActiveTexture(GL_TEXTURE0);
		gl.glGetIntegerv(GL_TEXTURE_BINDING_2D, &texture);
		gl.glGetIntegerv(GL_DEPTH_FUNC, &depthFunction);
		gl.glGetIntegerv(GL_BLEND_SRC_RGB, &sourceRgb);
		gl.glGetIntegerv(GL_BLEND_DST_RGB, &destinationRgb);
		gl.glGetIntegerv(GL_BLEND_SRC_ALPHA, &sourceAlpha);
		gl.glGetIntegerv(GL_BLEND_DST_ALPHA, &destinationAlpha);
		gl.glGetIntegerv(GL_BLEND_EQUATION_RGB, &equationRgb);
		gl.glGetIntegerv(GL_BLEND_EQUATION_ALPHA, &equationAlpha);
		gl.glGetFloatv(GL_COLOR_CLEAR_VALUE, clearColor);
		gl.glGetFloatv(GL_DEPTH_CLEAR_VALUE, &clearDepth);
		gl.glGetBooleanv(GL_DEPTH_WRITEMASK, &depthMask);
		gl.glGetBooleanv(GL_COLOR_WRITEMASK, colorMask);
		blend = gl.glIsEnabled(GL_BLEND);
		depth = gl.glIsEnabled(GL_DEPTH_TEST);
		cull = gl.glIsEnabled(GL_CULL_FACE);
		scissor = gl.glIsEnabled(GL_SCISSOR_TEST);
		stencil = gl.glIsEnabled(GL_STENCIL_TEST);
		polygonOffset = gl.glIsEnabled(GL_POLYGON_OFFSET_FILL);
	}

	~MistGLState()
	{
		gl.glBindFramebuffer(GL_DRAW_FRAMEBUFFER, drawFramebuffer);
		gl.glBindFramebuffer(GL_READ_FRAMEBUFFER, readFramebuffer);
		gl.glViewport(viewport[0], viewport[1], viewport[2], viewport[3]);
		gl.glUseProgram(program);
		gl.glBindVertexArray(vertexArray);
		gl.glBindBuffer(GL_ARRAY_BUFFER, arrayBuffer);
		gl.glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
		gl.glActiveTexture(GL_TEXTURE0);
		gl.glBindTexture(GL_TEXTURE_2D, texture);
		gl.glActiveTexture(activeTexture);
		gl.glDepthFunc(depthFunction);
		gl.glDepthMask(depthMask);
		gl.glColorMask(colorMask[0], colorMask[1], colorMask[2], colorMask[3]);
		gl.glClearColor(clearColor[0], clearColor[1], clearColor[2], clearColor[3]);
		gl.glClearDepthf(clearDepth);
		gl.glBlendFuncSeparate(sourceRgb, destinationRgb, sourceAlpha, destinationAlpha);
		gl.glBlendEquationSeparate(equationRgb, equationAlpha);
		const auto restore = [&](GLenum capability, GLboolean enabled) { if (enabled) gl.glEnable(capability); else gl.glDisable(capability); };
		restore(GL_BLEND, blend);
		restore(GL_DEPTH_TEST, depth);
		restore(GL_CULL_FACE, cull);
		restore(GL_SCISSOR_TEST, scissor);
		restore(GL_STENCIL_TEST, stencil);
		restore(GL_POLYGON_OFFSET_FILL, polygonOffset);
	}
};

LandscapeMist::LandscapeMist() = default;
LandscapeMist::~LandscapeMist() = default;

void LandscapeMist::prepareResources()
{
	if (mistResources) return;
	mistResources.reset(new LandscapeMistResources);
	auto& resources = *mistResources;
	resources.mesh = MistTerrain::generate();
	MistTerrain::initializeWorkspace(resources.mesh, resources.viewWorkspace);
	resources.vertices.reset(new QOpenGLBuffer(QOpenGLBuffer::VertexBuffer));
	resources.indices.reset(new QOpenGLBuffer(QOpenGLBuffer::IndexBuffer));
	resources.meshVao.reset(new QOpenGLVertexArrayObject);
	resources.vertices->create();
	resources.indices->create();
	resources.meshVao->create();
	resources.vertices->setUsagePattern(QOpenGLBuffer::DynamicDraw);
	resources.indices->setUsagePattern(QOpenGLBuffer::DynamicDraw);
	resources.vertices->bind();
	resources.vertices->allocate(static_cast<int>((resources.mesh.vertices.size() + 8192) * sizeof(MistTerrain::Vertex)));
	resources.vertices->write(0, resources.mesh.vertices.data(), static_cast<int>(resources.mesh.vertices.size() * sizeof(MistTerrain::Vertex)));
	resources.vertices->release();
	std::vector<quint8> noise(128 * 128);
	std::uint32_t random = 0x734f23a1u;
	for (auto& value : noise)
	{
		random ^= random << 13;
		random ^= random >> 17;
		random ^= random << 5;
		value = static_cast<quint8>(random >> 24);
	}
	resources.noise.reset(new QOpenGLTexture(QOpenGLTexture::Target2D));
	resources.noise->setSize(128, 128);
	resources.noise->setFormat(QOpenGLTexture::R8_UNorm);
	resources.noise->setMipLevels(1);
	resources.noise->allocateStorage(QOpenGLTexture::Red, QOpenGLTexture::UInt8);
	resources.noise->setData(QOpenGLTexture::Red, QOpenGLTexture::UInt8, noise.data());
	resources.noise->setMinMagFilters(QOpenGLTexture::Linear, QOpenGLTexture::Linear);
	resources.noise->setWrapMode(QOpenGLTexture::Repeat);
	resources.clock.start();
}

void LandscapeMist::draw(StelCore* core, bool onlyPolygon)
{
	if (onlyPolygon || !core->getFlagClearSky() || opacity <= .001f) return;
	const float drawOpacity = effectiveOpacity();
	if (drawOpacity <= .001f) return;
	auto& gl = *QOpenGLContext::currentContext()->extraFunctions();
	MistGLState state(gl);
	if (!initialized) initGL();
	prepareResources();
	auto& resources = *mistResources;
	if (!resources.vertices->isCreated() || !resources.indices->isCreated() ||
	    !resources.meshVao->isCreated() || !resources.noise->isStorageAllocated()) return;
	const StelProjectorP projector = core->getProjection(core->getAltAzModelViewTransform(StelCore::RefractionOff));
	const Vec4i viewport = projector->getViewport();
	if (viewport[2] <= 0 || viewport[3] <= 0) return;
	Vec3d viewDirection;
	const auto center = projector->getViewportCenter();
	if (!projector->unProject(center[0] + viewport[0], center[1] + viewport[1], viewDirection) ||
	    !std::isfinite(viewDirection[2]) || viewDirection.normSquared() < 1e-12) return;
	viewDirection.normalize();
	const double wideField = MistTerrain::wideFieldWeight(projector->getFov());
	const double flowAmount = MistTerrain::flowAmount(std::asin(std::max(-1., std::min(1., viewDirection[2]))), projector->getFov());
	const double targetPortal = MistTerrain::portalTarget(std::asin(std::max(-1., std::min(1., viewDirection[2]))), projector->getFov());
	const double elapsed = resources.clock.restart() * .001;
	if (!resources.portalInitialized)
	{
		resources.portal = targetPortal;
		resources.flow = flowAmount;
		resources.portalInitialized = true;
	}
	else
	{
		resources.portal = MistTerrain::advancePortal(resources.portal, targetPortal, elapsed);
		resources.flow = MistTerrain::advanceFlow(resources.flow, flowAmount, elapsed);
	}
	if (resources.portal < .0001 && targetPortal == 0.) return;
	if (!resources.surfaceProgram || !prevProjector || !projector->isSameProjection(*prevProjector))
	{
		prevProjector = projector;
		resources.viewSignature.clear();
		resources.surfaceProgram.reset(new QOpenGLShaderProgram);
		const auto vertexShader = StelOpenGL::globalShaderPrefix(StelOpenGL::VERTEX_SHADER) +
			projector->getProjectShader() + QByteArray(R"(
ATTRIBUTE highp vec3 terrainPosition;
ATTRIBUTE highp vec3 terrainNormal;
ATTRIBUTE highp float terrainFlow;
VARYING highp vec3 surfacePosition;
VARYING highp vec3 surfaceNormal;
VARYING highp float surfaceFlow;
VARYING highp vec2 startupFold;
uniform highp vec4 terrainViewport;
uniform highp vec2 startupLift;
float mistOrigamiAngle(float p) {
    if (p <= 0.0) return 0.0;
    if (p >= 1.0) return 1.5707963;
    float rise = 1.0 - pow(1.0 - min(p / 0.54, 1.0), 3.0);
    float post = max(0.0, (p - 0.42) / 0.58);
    float wobble = sin(post * 12.0) * exp(-post * 4.2) * 0.21 * smoothstep(0.32, 0.54, p);
    return clamp(rise * 1.5707963 + wobble, 0.0, 1.80);
}
void main() {
    vec3 pos = terrainPosition;
    vec3 rotNormal = terrainNormal;
    vec2 foldData = vec2(0.0, 0.0);
    if (startupLift.x < 1.5) {
        float radial = length(terrainPosition.xy);
        float distBand = clamp((radial - 180.0) / 4200.0, 0.0, 1.0);
        float layerIdx = floor(distBand * 4.0);
        float azNorm = fract(atan(terrainPosition.y, terrainPosition.x) / 6.2831853);
        float sector = floor(azNorm * 12.0);
        float sectorHash = fract(sin(sector * 127.1 + layerIdx * 311.7) * 43758.5453);
        float delay = (layerIdx / 4.0) * 0.34 + sectorHash * 0.24;
        float u = clamp((startupLift.x - delay) / 0.42, 0.0, 1.0);
        float theta = mistOrigamiAngle(u);
        float sinT = sin(theta);
        float cosT = cos(theta);
        float baseZ = -20.0;
        if (pos.z > baseZ) {
            float h = pos.z - baseZ;
            vec2 dirXY = terrainPosition.xy / max(radial, 1.0);
            // True 3D hinge rotation: ridge starts folded flat on ground and swings up & back by strut push
            pos.z = baseZ + h * sinT;
            pos.xy = terrainPosition.xy - dirXY * (h * cosT * 0.72);
            // Rotate 3D surface normal with the folding mountain facet so ceiling spotlight sweeps across it
            float nRad = dot(terrainNormal.xy, dirXY);
            vec2 nTan = terrainNormal.xy - dirXY * nRad;
            float nRadRot = nRad * sinT - terrainNormal.z * cosT;
            float nZRot = nRad * cosT + terrainNormal.z * sinT;
            rotNormal = normalize(vec3(nTan + dirXY * nRadRot, nZRot));
            foldData = vec2(max(0.0, cosT), sin(clamp(theta, 0.0, 1.5707963) * 2.0));
        }
    }
    vec3 window = project(pos);
    float distance = length(pos);
    vec2 clip = (window.xy - terrainViewport.xy) / terrainViewport.zw * 2. - 1.;
    float depth = distance / (distance + 128.);
    gl_Position = vec4(clip * distance, (depth * 2. - 1.) * distance, distance);
    surfacePosition = pos;
    surfaceNormal = rotNormal;
    surfaceFlow = terrainFlow;
    startupFold = foldData;
}
)");
		const auto fragmentShader = StelOpenGL::globalShaderPrefix(StelOpenGL::FRAGMENT_SHADER) + QByteArray(R"(
#ifdef GL_ES
precision highp float;
#endif
)") + projector->getUnProjectShader() + QByteArray(R"(
VARYING highp vec3 surfacePosition;
VARYING highp vec3 surfaceNormal;
VARYING highp float surfaceFlow;
VARYING highp vec2 startupFold;
uniform highp vec4 terrainViewport;
uniform sampler2D noiseTexture;
uniform float clockTime;
uniform float opacity;
uniform float portal;
uniform float flowAmount;
uniform float daylight;
uniform bool nightVision;
uniform bool vividAtmosphere;
uniform vec3 sunDirection;
uniform highp vec2 startupLift;
float softNoise(vec2 point) {
    vec2 cell = floor(point);
    vec2 blend = fract(point);
    blend = blend * blend * (3. - 2. * blend);
    return texture(noiseTexture, (cell + blend + .5) / 128.).r;
}
float terrainIllumination(float solarHeight) {
    return smoothstep(-.30, .12, solarHeight);
}
float aerialPerspective(float distance, float haze) {
    return 1. - exp(-distance * (.00028 + .00006 * haze + .00000009 * distance));
}
void main() {
    float distance = length(surfacePosition);
    vec3 direction = surfacePosition / max(distance, .0001);
    bool valid = false;
    vec3 ray = unProject(gl_FragCoord.x + terrainViewport.x, gl_FragCoord.y + terrainViewport.y, valid);
    if (!valid || !(length(ray) > .00001) || dot(normalize(ray), direction) < .995) discard;
    float altitude = asin(clamp(direction.z, -1., 1.));
    float lowerFade = mix(1., smoothstep(-1.32, -.30, altitude), flowAmount);
    if (opacity * portal * lowerFade <= .00001) discard;
    vec3 normal = normalize(surfaceNormal);
    float illumination = terrainIllumination(sunDirection.z);
    float twilight = smoothstep(-.30, -.06, sunDirection.z) * (1. - smoothstep(.02, .28, sunDirection.z));
    vec2 horizontal = direction.xy / max(length(direction.xy), .0001);
    float sunward = smoothstep(-.3, .85, dot(horizontal, sunDirection.xy));
    vec3 skyTint = mix(vec3(.10, .12, .17), vec3(.37, .46, .58), daylight);
    vec3 duskTint = vividAtmosphere ? mix(vec3(.27, .23, .34), vec3(.53, .34, .24), sunward)
                                  : mix(vec3(.24, .25, .30), vec3(.39, .32, .28), sunward);
    skyTint = mix(skyTint, duskTint, twilight * .75);
    vec3 groundTint = mix(vec3(.052, .060, .075), vec3(.29, .34, .43), daylight);
    groundTint = mix(groundTint, duskTint * .48, twilight * .45);
    float ribbon = 1.;
    if (flowAmount > .001) {
        vec2 wind = vec2(clockTime * .09, -clockTime * .065);
        float groundDistance = length(surfacePosition.xy);
        vec2 groundDirection = surfacePosition.xy / max(groundDistance, .001);
        vec2 edgePoint = groundDirection * 3.;
        float billow = softNoise(edgePoint + wind);
        float detail = softNoise(edgePoint * 2.3 - wind * .6);
        float front = surfaceFlow;
        float drift = .08 * (billow - .5) + .025 * (detail - .5);
        float edge = front + drift;
        float solid = smoothstep(.64, 1.08, edge);
        float nearOffset = (edge - .53) / .18;
        float nearWave = .35 * exp(-nearOffset * nearOffset);
        float outerEdge = front + drift * .6 + .04 * (detail - .5);
        float outerOffset = (outerEdge - .27) / .13;
        float outerWave = .12 * exp(-outerOffset * outerOffset);
        ribbon = (1. - (1. - solid) * (1. - nearWave) * (1. - outerWave)) * smoothstep(0., .12, surfaceFlow);
    }
    float coverage = lowerFade * mix(1., ribbon, flowAmount);
    float alpha = opacity * portal * coverage;
    vec3 lightingNormal = normalize(vec3(normal.xy * 2., normal.z));
    float sideLight = max(dot(lightingNormal, sunDirection), 0.);
    vec3 surface = groundTint * (.50 + .50 * sideLight);
    float fog = aerialPerspective(distance, .5);
    vec3 color = mix(surface, skyTint, fog) * illumination;
    if (startupLift.x < 1.5) {
        if (startupLift.x <= 0.002 && altitude > -0.002) discard;
        // Directional overhead observatory spotlight sweeping across the folding 3D origami ridge slopes
        float stageSpot = max(dot(normal, normalize(vec3(0.08, 0.22, 0.97))), 0.0);
        float foldSheen = pow(startupFold.x, 1.15) * (0.12 + 0.34 * stageSpot);
        float creaseRim = smoothstep(0.06, 0.42, normal.z) * (0.35 + 0.65 * startupFold.y);
        vec3 silhouette = vec3(0.012, 0.018, 0.032)
            + creaseRim * vec3(0.038, 0.062, 0.105)
            + foldSheen * vec3(0.18, 0.28, 0.44);
        color = mix(silhouette, color, startupLift.y);
    }
    if (nightVision) color = vec3(dot(color, vec3(.3, .59, .11)), 0., 0.);
    gl_FragDepth = distance / (distance + 128.);
    FRAG_COLOR = vec4(color * alpha, alpha);
}
)");
		if (!resources.surfaceProgram->addShaderFromSourceCode(QOpenGLShader::Vertex, vertexShader) ||
		    !resources.surfaceProgram->addShaderFromSourceCode(QOpenGLShader::Fragment, fragmentShader))
		{
			qWarning() << "Mist mesh shader:" << resources.surfaceProgram->log();
			return;
		}
		resources.surfaceProgram->bindAttributeLocation("terrainPosition", 0);
		resources.surfaceProgram->bindAttributeLocation("terrainNormal", 1);
		resources.surfaceProgram->bindAttributeLocation("terrainFlow", 2);
		if (!StelPainter::linkProg(resources.surfaceProgram.get(), "Mist mesh")) return;
	}
	if (!renderProgram)
	{
		renderProgram.reset(new QOpenGLShaderProgram);
		const auto vertexShader = StelOpenGL::globalShaderPrefix(StelOpenGL::VERTEX_SHADER) + QByteArray(R"(
ATTRIBUTE highp vec2 vertex;
VARYING highp vec2 terrainUv;
void main() { terrainUv = vertex * .5 + .5; gl_Position = vec4(vertex, 0., 1.); }
)");
		const auto fragmentShader = StelOpenGL::globalShaderPrefix(StelOpenGL::FRAGMENT_SHADER) + QByteArray(R"(
#ifdef GL_ES
precision highp float;
#endif
VARYING highp vec2 terrainUv;
uniform sampler2D terrainColor;
void main() { FRAG_COLOR = texture(terrainColor, terrainUv); }
)");
		if (!renderProgram->addShaderFromSourceCode(QOpenGLShader::Vertex, vertexShader) ||
		    !renderProgram->addShaderFromSourceCode(QOpenGLShader::Fragment, fragmentShader)) return;
		renderProgram->bindAttributeLocation("vertex", SKY_VERTEX_ATTRIB_INDEX);
		if (!StelPainter::linkProg(renderProgram.get(), "Mist mesh composite")) return;
	}
	if (!renderProgram->isLinked() || !resources.surfaceProgram->isLinked()) return;
	std::vector<double> signature;
	const auto transform = projector->getModelViewTransform()->getApproximateLinearTransfo();
	const auto projection = projector->getProjectionMatrix();
	for (int index = 0; index < 16; ++index)
	{
		signature.push_back(transform[index]);
		signature.push_back(projection[index]);
	}
	signature.push_back(projector->getPixelPerRadAtCenter());
	signature.push_back(center[0]);
	signature.push_back(center[1]);
	const auto& projectorParams = core->getCurrentStelProjectorParams();
	signature.push_back(projectorParams.flipHorz);
	signature.push_back(projectorParams.flipVert);
	signature.push_back(projectorParams.widthStretch);
	signature.push_back(projectorParams.devicePixelsPerPixel);
	signature.push_back(projectorParams.maskType);
	for (int index = 0; index < 4; ++index) signature.push_back(viewport[index]);
	const bool profileMist = resources.viewWorkspace.profileFrames++ % 60 == 0;
	struct MistSubmissionProfile
	{
		QElapsedTimer timer;
		bool enabled;
		~MistSubmissionProfile()
		{
			if (enabled && timer.isValid()) qDebug() << "Mist mesh CPU draw-resolve-composite submission ms (not GPU time)" << timer.nsecsElapsed() / 1.e6;
		}
	};
	MistSubmissionProfile submissionProfile{{}, profileMist};
	double preparationMs = 0.;
	double uploadMs = 0.;
	const bool viewChanged = !MistTerrain::sameViewSignature(signature, resources.viewSignature);
	double signatureDelta = 0.;
	int signatureField = -1;
	if (profileMist && signature.size() == resources.viewSignature.size())
		for (std::size_t index = 0; index < signature.size(); ++index)
		{
			const double delta = std::abs(signature[index] - resources.viewSignature[index]);
			if (delta > signatureDelta) { signatureDelta = delta; signatureField = static_cast<int>(index); }
		}
	const auto& cap = projector->getBoundingCap();
	const auto projectionType = core->getCurrentProjectionType();
	const bool coneEnabled = (projectionType == StelCore::ProjectionStereographic || projectionType == StelCore::ProjectionFisheye) &&
		projector->getFov() <= 100. && projector->getViewportCenterOffset().normSquared() < 1.e-12 &&
		std::abs(projectorParams.widthStretch - 1.) < 1.e-6 && cap.d > .06 && cap.d <= 1. &&
		std::isfinite(cap.n[0]) && std::isfinite(cap.n[1]) && std::isfinite(cap.n[2]);
	if (viewChanged)
	{
		QElapsedTimer viewTimer;
		viewTimer.start();
		const auto toPoint = [](const MistTerrain::Vertex& vertex) {
			return Vec3d(vertex.position[0], vertex.position[1], vertex.position[2]);
		};
		const auto project = [&](const MistTerrain::Vertex& vertex) {
			Vec3d window;
			const bool valid = projector->project(toPoint(vertex), window);
			const bool finite = std::isfinite(window[0]) && std::isfinite(window[1]) &&
			                    std::abs(window[0]) < 1.e9 && std::abs(window[1]) < 1.e9;
			return MistTerrain::ScreenPoint{finite ? window[0] - viewport[0] : -1.e9,
			                                finite ? window[1] - viewport[1] : -1.e9, valid && finite};
		};
		const auto crossesSeam = [&](const MistTerrain::Vertex& first, const MistTerrain::Vertex& second) {
			return projector->intersectViewportDiscontinuity(toPoint(first), toPoint(second));
		};
		MistTerrain::ViewCone viewCone;
		if (coneEnabled)
		{
			viewCone.axis = MistTerrain::normalized({cap.n[0], cap.n[1], cap.n[2]});
			viewCone.radius = std::acos(cap.d) + 3. * M_PI / 180.;
		}
		const auto& visible = MistTerrain::prepareVisibleMesh(resources.mesh, resources.viewWorkspace, project, crossesSeam, viewport[2], viewport[3], viewCone, true, coneEnabled);
		preparationMs = viewTimer.nsecsElapsed() / 1.e6;
		viewTimer.restart();
		resources.meshVao->bind();
		resources.vertices->bind();
		const auto baseVertices = resources.mesh.vertices.size();
		if (visible.vertices.size() > baseVertices)
			resources.vertices->write(static_cast<int>(baseVertices * sizeof(MistTerrain::Vertex)), visible.vertices.data() + baseVertices,
			                           static_cast<int>((visible.vertices.size() - baseVertices) * sizeof(MistTerrain::Vertex)));
		resources.indices->bind();
		const int indexBytes = static_cast<int>(visible.indices.size() * sizeof(std::uint32_t));
		if (indexBytes > resources.indexCapacity)
		{
			resources.indexCapacity = std::max(indexBytes, resources.indexCapacity * 2);
			resources.indices->allocate(resources.indexCapacity);
		}
		if (indexBytes > 0) resources.indices->write(0, visible.indices.data(), indexBytes);
		gl.glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, sizeof(MistTerrain::Vertex), nullptr);
		gl.glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, sizeof(MistTerrain::Vertex), reinterpret_cast<const void*>(3 * sizeof(float)));
		gl.glVertexAttribPointer(2, 1, GL_FLOAT, GL_FALSE, sizeof(MistTerrain::Vertex), reinterpret_cast<const void*>(6 * sizeof(float)));
		gl.glEnableVertexAttribArray(0);
		gl.glEnableVertexAttribArray(1);
		gl.glEnableVertexAttribArray(2);
		resources.meshVao->release();
		resources.vertices->release();
		resources.indexCount = static_cast<int>(visible.indices.size());
		resources.viewSignature = signature;
		uploadMs = viewTimer.nsecsElapsed() / 1.e6;
	}
	if (profileMist)
		qDebug() << "Mist mesh profile changed/signatureDelta/field/type/fov/capD/offset/stretch/cone/fast/prepMs/uploadMs/projected/candidate/edges/midpoints/rounds/triangles/indexBytes/viewport/samples"
		         << viewChanged << signatureDelta << signatureField << projectionType << projector->getFov() << cap.d
		         << projector->getViewportCenterOffset().normSquared() << projectorParams.widthStretch << coneEnabled
		         << resources.viewWorkspace.usedFastPath << preparationMs << uploadMs << (viewChanged ? resources.viewWorkspace.projectedCount : 0)
		         << resources.viewWorkspace.candidateTriangles << (viewChanged ? resources.viewWorkspace.edgeChecks : 0) << (viewChanged ? resources.viewWorkspace.midpointProjections : 0)
		         << (viewChanged ? resources.viewWorkspace.refinementRounds : 0) << resources.indexCount / 3 << resources.indexCount * sizeof(std::uint32_t)
		         << viewport[2] << viewport[3] << resources.samples;
	submissionProfile.timer.start();
	if (resources.indexCount == 0) return;
	const QSize size(viewport[2], viewport[3]);
	if (!resources.target || resources.target->size() != size)
	{
		resources.target.reset();
		resources.resolved.reset();
		GLint maximumSamples = 0;
		gl.glGetIntegerv(GL_MAX_SAMPLES, &maximumSamples);
		QOpenGLFramebufferObjectFormat format;
		format.setAttachment(QOpenGLFramebufferObject::CombinedDepthStencil);
		format.setInternalTextureFormat(GL_RGBA8);
		format.setSamples(maximumSamples >= 2 ? 2 : 0);
		resources.target.reset(new QOpenGLFramebufferObject(size, format));
		if (!resources.target->isValid())
		{
			format.setSamples(0);
			resources.target.reset(new QOpenGLFramebufferObject(size, format));
		}
		resources.samples = resources.target->format().samples();
		if (resources.samples > 0)
		{
			QOpenGLFramebufferObjectFormat resolveFormat;
			resolveFormat.setInternalTextureFormat(GL_RGBA8);
			resources.resolved.reset(new QOpenGLFramebufferObject(size, resolveFormat));
		}
		if (!resources.target->isValid() || (resources.resolved && !resources.resolved->isValid()))
		{
			qWarning() << "Mist mesh framebuffer allocation failed";
			return;
		}
		if (resources.samples == 0) qWarning() << "Mist mesh: multisampling unavailable; using native-resolution depth rendering";
	}
	if (!resources.target->isValid() || (resources.resolved && !resources.resolved->isValid())) return;
	resources.target->bind();
	gl.glViewport(0, 0, size.width(), size.height());
	gl.glDisable(GL_BLEND);
	gl.glDisable(GL_CULL_FACE);
	gl.glDisable(GL_SCISSOR_TEST);
	gl.glDisable(GL_STENCIL_TEST);
	gl.glDisable(GL_POLYGON_OFFSET_FILL);
	gl.glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
	gl.glDepthMask(GL_TRUE);
	gl.glEnable(GL_DEPTH_TEST);
	gl.glDepthFunc(GL_LESS);
	gl.glClearColor(0., 0., 0., 0.);
	gl.glClearDepthf(1.);
	gl.glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
	auto& program = *resources.surfaceProgram;
	program.bind();
	projector->setProjectUniforms(program);
	projector->setUnProjectUniforms(program);
	program.setUniformValue("terrainViewport", QVector4D(viewport[0], viewport[1], viewport[2], viewport[3]));
	program.setUniformValue("clockTime", animationTime);
	program.setUniformValue("opacity", drawOpacity);
	program.setUniformValue("portal", static_cast<float>(resources.portal + (1. - resources.portal) * wideField));
	program.setUniformValue("flowAmount", static_cast<float>(resources.flow * (1. - wideField)));
	program.setUniformValue("daylight", static_cast<float>(qBound(0.0, getBrightness(), 1.0)));
	program.setUniformValue("nightVision", StelApp::getInstance().getVisionModeNight());
	program.setUniformValue("vividAtmosphere", GETSTELMODULE(LandscapeMgr)->getFlagVividAtmosphere());
	program.setUniformValue("sunDirection", sunDirection.toQVector());
	program.setUniformValue("startupLift", QVector2D(OhosStartupChoreography::landscapeLift(), OhosStartupChoreography::landscapeIllum()));
	program.setUniformValue("noiseTexture", 0);
	resources.noise->bind(0);
	resources.meshVao->bind();
	gl.glDrawElements(GL_TRIANGLES, resources.indexCount, GL_UNSIGNED_INT, nullptr);
	resources.meshVao->release();
	program.release();
	if (resources.samples > 0)
		QOpenGLFramebufferObject::blitFramebuffer(resources.resolved.get(), resources.target.get(), GL_COLOR_BUFFER_BIT, GL_NEAREST);
	gl.glBindFramebuffer(GL_FRAMEBUFFER, state.drawFramebuffer);
	gl.glViewport(viewport[0], viewport[1], viewport[2], viewport[3]);
	if (state.scissor) gl.glEnable(GL_SCISSOR_TEST);
	if (state.stencil) gl.glEnable(GL_STENCIL_TEST);
	gl.glColorMask(state.colorMask[0], state.colorMask[1], state.colorMask[2], state.colorMask[3]);
	gl.glDisable(GL_DEPTH_TEST);
	gl.glDepthMask(GL_FALSE);
	gl.glEnable(GL_BLEND);
	gl.glBlendEquation(GL_FUNC_ADD);
	gl.glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
	renderProgram->bind();
	renderProgram->setUniformValue("terrainColor", 0);
	gl.glActiveTexture(GL_TEXTURE0);
	gl.glBindTexture(GL_TEXTURE_2D, resources.samples > 0 ? resources.resolved->texture() : resources.target->texture());
	bindVAO();
	gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
	releaseVAO();
	renderProgram->release();
}

void LandscapeOldStyle::load(const QSettings& landscapeIni, const QString& landscapeId)
{
	// TODO: put values into hash and call create() method to consolidate code
	loadCommon(landscapeIni, landscapeId);
	// rows, cols have been loaded already, but with different defaults.
	// GZ Hey, they are not used altogether! Resolution is constant, below!
	//rows = landscapeIni.value("landscape/tesselate_rows", 8).toInt();
	//cols = landscapeIni.value("landscape/tesselate_cols", 16).toInt();
	QString type = landscapeIni.value("landscape/type").toString();
	if(type != "old_style")
	{
		qWarning() << "Landscape type mismatch for landscape " << landscapeId
				   << ", expected old_style, found " << type << ".  No landscape in use.";
		validLandscape = false;
		return;
	}

	nbDecorRepeat      = static_cast<unsigned short>(landscapeIni.value("landscape/nb_decor_repeat", 1).toUInt());
	fogAltAngle        = landscapeIni.value("landscape/fog_alt_angle", 0.).toFloat();
	fogAngleShift      = landscapeIni.value("landscape/fog_angle_shift", 0.).toFloat();
	decorAltAngle      = landscapeIni.value("landscape/decor_alt_angle", 0.).toFloat();
	decorAngleShift    = landscapeIni.value("landscape/decor_angle_shift", 0.).toFloat();
	angleRotateZ       = landscapeIni.value("landscape/decor_angle_rotatez", 0.).toFloat()  * M_PI_180f;
	groundAngleShift   = landscapeIni.value("landscape/ground_angle_shift", 0.).toFloat()   * M_PI_180f;
	groundAngleRotateZ = landscapeIni.value("landscape/ground_angle_rotatez", 0.).toDouble() * M_PI_180;
	drawGroundFirst    = landscapeIni.value("landscape/draw_ground_first", false).toBool();
	tanMode            = landscapeIni.value("landscape/tan_mode", false).toBool();
	calibrated         = landscapeIni.value("landscape/calibrated", false).toBool();

	auto& texMan = StelApp::getInstance().getTextureManager();
	// Load sides textures
	nbSideTexs = static_cast<unsigned short>(landscapeIni.value("landscape/nbsidetex", 0).toUInt());
	sideTexs = new StelTextureSP[static_cast<size_t>(nbSideTexs)*2]; // 0.14: allow upper half for light textures!
	const auto texParams = StelTexture::Params().enableMipmapGen().enableMipmapFilter();
	for (unsigned int i=0; i<nbSideTexs; ++i)
	{
		QString textureKey = QString("landscape/tex%1").arg(i);
		QString textureName = landscapeIni.value(textureKey).toString();
		const QString texturePath = getTexturePath(textureName, landscapeId);
		sideTexs[i] = texMan.createTexture(texturePath, texParams);
		// GZ: To query the textures, also keep an array of QImage*, but only
		// if that query is not going to be prevented by the polygon that already has been loaded at that point...
		if ( (!horizonPolygon) && calibrated ) { // for uncalibrated landscapes the texture is currently never queried, so no need to store.
			QImage *image = new QImage(texturePath);
			if (image->isNull())
				qWarning() << "Null image (out of memory!) in Landscape!";
			sidesImages.append(image); // indices identical to those in sideTexs
			memorySize+=(image->sizeInBytes());
		}
		// Also allow light textures. The light textures must cover the same geometry as the sides. It is allowed that not all or even any light textures are present!
		textureKey = QString("landscape/light%1").arg(i);
		textureName = landscapeIni.value(textureKey).toString();
		if (textureName.length())
		{
			const QString lightTexturePath = getTexturePath(textureName, landscapeId);
			sideTexs[nbSideTexs+i] = texMan.createTexture(lightTexturePath, texParams);
			if(sideTexs[nbSideTexs+i])
				memorySize+=sideTexs[nbSideTexs+i]->getGlSize();
		}
		else
			sideTexs[nbSideTexs+i].clear();
	}
	if ( (!horizonPolygon) && calibrated )
	{
		Q_ASSERT(sidesImages.size()==nbSideTexs);
	}
	QMap<unsigned int, unsigned int> texToSide;
	// Init sides parameters
	nbSide = static_cast<unsigned short>(landscapeIni.value("landscape/nbside", 0).toUInt());
	sides = new landscapeTexCoord[static_cast<size_t>(nbSide)];
	for (unsigned int i=0;i<nbSide;++i)
	{
		const QString key = QString("landscape/side%1").arg(i);                             // e.g. side0
		//sscanf(s.toLocal8Bit(),"tex%d:%f:%f:%f:%f",&texnum,&a,&b,&c,&d);
		const QStringList parameters = landscapeIni.value(key).toString().split(':');  // e.g. tex0:0:0:1:1
		//TODO: How should be handled an invalid texture description?
		QString textureName = parameters.value(0);                                    // tex0
		unsigned int texnum = textureName.right(textureName.length() - 3).toUInt();             // 0
		sides[i].tex = sideTexs[texnum];
		sides[i].tex_illum = sideTexs[nbSide+texnum];
		sides[i].texCoords[0] = parameters.at(1).toFloat();
		sides[i].texCoords[1] = parameters.at(2).toFloat();
		sides[i].texCoords[2] = parameters.at(3).toFloat();
		sides[i].texCoords[3] = parameters.at(4).toFloat();
		//qDebug() << i << texnum << sides[i].texCoords[0] << sides[i].texCoords[1] << sides[i].texCoords[2] << sides[i].texCoords[3];

		// Prior to precomputing the sides, we used to match E to side0.
		// In r4598 the precomputing was put in place and caused a problem for
		// old_style landscapes which had a z rotation on the side textures
		// and where side0 did not map to tex0
		// texToSide is a nasty hack to replace the old behaviour.
		// GZ for V0.13: I put the zrotation to the draw call (like for all other landscapes).
		// Maybe this can be again simplified?
		texToSide[i] = texnum;
	}
	const QString groundTexName = landscapeIni.value("landscape/groundtex").toString();
	const QString groundTexPath = getTexturePath(groundTexName, landscapeId);
	groundTex = texMan.createTexture(groundTexPath, texParams);
	if (groundTex)
		memorySize+=groundTex->getGlSize();

	const QString fogTexName = landscapeIni.value("landscape/fogtex").toString();
	const QString fogTexPath = getTexturePath(fogTexName, landscapeId);
	fogTex = texMan.createTexture(fogTexPath, StelTexture::Params().enableMipmapGen().setWrapMode(GL_REPEAT));
	if (fogTex)
		memorySize+=fogTex->getGlSize();

	// Precompute the vertex arrays for ground display
	// Make slices_per_side=(3<<K) so that the innermost polygon of the fandisk becomes a triangle:
	//const int slices_per_side = 3*64/(nbDecorRepeat*nbSide);
	//if (slices_per_side<=0) // GZ: How can negative ever happen?
	//	slices_per_side = 1;
	const auto slices_per_side = static_cast<unsigned short>(qMax(3u*64u/(nbDecorRepeat*nbSide), 1u));

	// draw a fan disk instead of a ordinary disk to that the inner slices
	// are not so slender. When they are too slender, culling errors occur
	// in cylinder projection mode.
	unsigned short int slices_inside = nbSide*slices_per_side*nbDecorRepeat;
	uint level = 0;
	while ((slices_inside&1)==0 && slices_inside > 4)
	{
		++level;
		slices_inside>>=1;
	}
	StelPainter::computeFanDisk(static_cast<float>(radius), slices_inside, level, groundVertexArr, groundTexCoordArr); //comaVertexArr, comaTexCoordArr);


	// Precompute the vertex arrays for side display. The geometry of the sides is always a cylinder.
	// The texture is split into regular quads.

	// GZ: the original code for vertical placement makes unfortunately no sense. There are many approximately-fitted landscapes, though.
	// I added a switch "calibrated" for the ini file. If true, it works as this landscape apparently was originally intended,
	// if false (or missing) it uses the original code.
	// I corrected the texture coordinates so that decorAltAngle is the total vertical angle, decorAngleShift the lower angle,
	// and the texture in between is correctly stretched.
	// I located an undocumented switch tan_mode, maybe tan_mode=true means cylindrical panorama projection instead of equirectangular.
	// Since V0.13, calibrated&&tanMode also works!
	// In calibrated && !tan_mode, the vertical position is computed correctly, so that quads off the horizon are larger.
	// in calibrated &&  tan_mode, d_z can become a constant because the texture is already predistorted in cylindrical projection.
	const unsigned short int stacks = (calibrated ? 16u : 8u); // GZ: 8->16, I need better precision.
	float z0, d_z;
	if (calibrated)
	{
		if (tanMode) // cylindrical pano: linear in d_z, simpler.
		{
			z0=  static_cast<float>(radius)*std::tan(decorAngleShift*M_PI_180f);
			d_z=(static_cast<float>(radius)*std::tan((decorAltAngle+decorAngleShift)*M_PI_180f) - z0)/stacks;
		}
		else // equirectangular pano: angular z, requires more work in the loop below!
		{
			z0=decorAngleShift;
			d_z=decorAltAngle/stacks;
		}
	}
	else // buggy code, but legacy.
	{
		z0 =static_cast<float>(radius)*(tanMode ? std::tan(decorAngleShift*M_PI_180f)
							: std::sin(decorAngleShift*M_PI_180f));
		d_z=static_cast<float>(radius)*(tanMode ? std::tan(decorAltAngle  *M_PI_180f)/stacks
							: std::sin(decorAltAngle  *M_PI_180f)/stacks);
	}

	const float alpha = 2.f*M_PIf/(nbDecorRepeat*nbSide*slices_per_side); //delta_azimuth
	const float ca = std::cos(alpha);
	const float sa = std::sin(alpha);
	float y0 = static_cast<float>(radius);
	float x0 = 0.0f;
	unsigned short int limit;

	LOSSide precompSide;
	precompSide.arr.primitiveType=StelVertexArray::Triangles;
	for (unsigned int n=0;n<nbDecorRepeat;n++)
	{
		for (unsigned int i=0;i<nbSide;i++)
		{
			unsigned int ti;
			if (texToSide.contains(i))
				ti = texToSide[i];
			else
			{
				qDebug() << QString("LandscapeOldStyle::load ERROR: found no "
						    "corresponding tex value for side%1").arg(i);
				break;
			}
			precompSide.arr.vertex.resize(0);
			precompSide.arr.texCoords.resize(0);
			precompSide.arr.indices.resize(0);
			precompSide.tex=sideTexs[ti];
			precompSide.light=false;

			float tx0 = sides[ti].texCoords[0];
			const float d_tx = (sides[ti].texCoords[2]-sides[ti].texCoords[0]) / slices_per_side;
			const float d_ty = (sides[ti].texCoords[3]-sides[ti].texCoords[1]) / stacks;
			for (unsigned short int j=0;j<slices_per_side;j++)
			{
				const float y1 = y0*ca - x0*sa;
				const float x1 = y0*sa + x0*ca;
				const float tx1 = tx0 + d_tx;
				float z = z0;
				float ty0 = sides[ti].texCoords[1];
				limit = static_cast<unsigned short int>(stacks*2u);
				for (unsigned short int k=0u;k<=limit;k+=2u)
				{
					precompSide.arr.texCoords << Vec2f(tx0, ty0) << Vec2f(tx1, ty0);
					if (calibrated && !tanMode)
					{
						double tanZ=radius * static_cast<double>(std::tan(z*M_PI_180f));
						precompSide.arr.vertex << Vec3d(static_cast<double>(x0),
										static_cast<double>(y0), tanZ)
								       << Vec3d(static_cast<double>(x1),
										static_cast<double>(y1), tanZ);
					} else
					{
						precompSide.arr.vertex << Vec3d(static_cast<double>(x0),
										static_cast<double>(y0), static_cast<double>(z))
								       << Vec3d(static_cast<double>(x1),
										static_cast<double>(y1), static_cast<double>(z));
					}
					z += d_z;
					ty0 += d_ty;
				}
				unsigned short int offset = j*(stacks+1u)*2u;
				limit = static_cast<unsigned short int>(stacks*2u+2u);
				for (unsigned short int k = 2;k<limit;k+=2u)
				{
					precompSide.arr.indices << offset+k-2 << offset+k-1 << offset+k;
					precompSide.arr.indices << offset+k   << offset+k-1 << offset+k+1;
				}
				y0 = y1;
				x0 = x1;
				tx0 = tx1;
			}
			precomputedSides.append(precompSide);
			if (sideTexs[ti+nbSide])
			{
				precompSide.light=true;
				precompSide.tex=sideTexs[ti+nbSide];
				precomputedSides.append(precompSide);	// These sides are not called by strict index!
									// May be 9 for 8 sidetexs plus 1-only light panel
			}
		}
	}
	//qDebug() << "OldStyleLandscape" << landscapeId << "loaded, mem size:" << memorySize;
}

void LandscapeOldStyle::draw(StelCore* core, bool onlyPolygon)
{
	if(!StelOpenGL::globalShaderPrefix(StelOpenGL::FRAGMENT_SHADER).contains("textureGrad_SUPPORTED"))
	{
		drawLowGL(core, onlyPolygon);
		return;
	}

	if(!initialized) initGL();
	if(!validLandscape) return;
	if(landFader.getInterstate()==0.f) return;

	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);
	transfo->combine(Mat4d::zrotation(-static_cast<double>(angleRotateZ+angleRotateZOffset)));
	const StelProjectorP prj = core->getProjection(transfo);

	if(!renderProgram || !prevProjector || !prj->isSameProjection(*prevProjector))
	{
		renderProgram.reset(new QOpenGLShaderProgram);
		prevProjector = prj;

		const auto vert =
			StelOpenGL::globalShaderPrefix(StelOpenGL::VERTEX_SHADER) +
			R"(
ATTRIBUTE highp vec3 vertex;
VARYING highp vec3 ndcPos;
void main()
{
	gl_Position = vec4(vertex, 1.);
	ndcPos = vertex;
}
)";
		bool ok = renderProgram->addShaderFromSourceCode(QOpenGLShader::Vertex, vert);
		if(!renderProgram->log().isEmpty())
			qWarning().noquote() << "LandscapeOldStyle: Warnings while compiling vertex shader:\n"
					     << renderProgram->log();
		if(!ok) return;

		const auto frag =
			StelOpenGL::globalShaderPrefix(StelOpenGL::FRAGMENT_SHADER) +
			R"(
#ifdef GL_ES
precision highp float;
#endif
)" +
			prj->getUnProjectShader() +
			R"(
VARYING highp vec3 ndcPos;
uniform int whatToRender;
uniform int totalNumberOfSides;
uniform int firstSideInBatch;
uniform int numberOfSidesInBatch;
uniform int sidePresenceMask;
uniform vec4 perSideTexCoords[8];
uniform sampler2D sideTex0;
uniform sampler2D sideTex1;
uniform sampler2D sideTex2;
uniform sampler2D sideTex3;
uniform sampler2D sideTex4;
uniform sampler2D sideTex5;
uniform sampler2D sideTex6;
uniform sampler2D sideTex7;
uniform sampler2D mapTex;
uniform mat4 projectionMatrixInverse;
uniform float vshift; // tan (or sin) of {ground,fog}_angle_shift
uniform float decorAngleShift;
uniform float sideAngularHeight;
uniform float fogCylinderHeight;
uniform bool calibrated;
uniform bool tanMode;
uniform vec4 brightness;
uniform vec2 startupLift;

vec4 sampleSideTexture(int sideIndex, const highp vec2 texc, const vec2 texDx, const vec2 texDy)
{
	sideIndex -= firstSideInBatch;
	if(sideIndex==0 && (sidePresenceMask&  1)!=0) return textureGrad(sideTex0, texc, texDx, texDy);
	if(sideIndex==1 && (sidePresenceMask&  2)!=0) return textureGrad(sideTex1, texc, texDx, texDy);
	if(sideIndex==2 && (sidePresenceMask&  4)!=0) return textureGrad(sideTex2, texc, texDx, texDy);
	if(sideIndex==3 && (sidePresenceMask&  8)!=0) return textureGrad(sideTex3, texc, texDx, texDy);
	if(sideIndex==4 && (sidePresenceMask& 16)!=0) return textureGrad(sideTex4, texc, texDx, texDy);
	if(sideIndex==5 && (sidePresenceMask& 32)!=0) return textureGrad(sideTex5, texc, texDx, texDy);
	if(sideIndex==6 && (sidePresenceMask& 64)!=0) return textureGrad(sideTex6, texc, texDx, texDy);
	if(sideIndex==7 && (sidePresenceMask&128)!=0) return textureGrad(sideTex7, texc, texDx, texDy);
	return vec4(0);
}

void main(void)
{
	const highp float PI = 3.14159265;
	highp vec4 winPos = projectionMatrixInverse * vec4(ndcPos, 1);
	bool unprojectSuccess = false;
	highp vec3 modelPos = unProject(winPos.x, winPos.y, unprojectSuccess).xyz;
	// First we must compute the derivatives of texture coordinates, and only
	// then decide whether we want to display the !unprojectSuccess case.

	highp vec3 viewDir = normalize(modelPos);

	vec4 color;
	float foldCos = 0.0;
	float foldActive = 0.0;
	float foldEdge = 0.0;
	bool origamiClipped = false;
	if(whatToRender == -1) // ground
	{
		highp vec2 centeredTexCoords = viewDir.z!=0. ? vshift / viewDir.z * viewDir.xy
		                                             : vec2(0);
		highp vec2 texc = (centeredTexCoords + 1.) / 2.;
		vec2 texDx = dFdx(texc);
		vec2 texDy = dFdy(texc);

		// Now that all dFdx/dFdy are computed, we can early return if needed.
		if(!unprojectSuccess)
		{
			FRAG_COLOR = vec4(0);
			return;
		}
		if(viewDir.z > 0. || length(centeredTexCoords) > 1.)
		{
			FRAG_COLOR = vec4(0);
			return;
		}

		color = textureGrad(mapTex, texc, texDx, texDy);
	}
	else if(whatToRender == -2) // fog
	{
		highp float azimuth = atan(viewDir.x, viewDir.y);
		if(azimuth<0.) azimuth += 2.*PI;
		highp float s = azimuth/(2.*PI);

		highp float tanElevation = viewDir.z / sqrt(1. - viewDir.z*viewDir.z);
		highp float t = (tanElevation - vshift) / fogCylinderHeight;

		highp vec2 texc = vec2(s,t);
		vec2 texDx = dFdx(texc);
		vec2 texDy = dFdy(texc);

		// Now that all dFdx/dFdy are computed, we can early return if needed.
		if(!unprojectSuccess)
		{
			FRAG_COLOR = vec4(0);
			return;
		}
		if(t<0. || t>1.)
		{
			FRAG_COLOR = vec4(0);
			return;
		}
		color = textureGrad(mapTex, texc, texDx, texDy);
	}
	else
	{
		highp float sideAngularWidth = 2.*PI/float(totalNumberOfSides);
		highp float sidePosition = fract(atan(viewDir.x, viewDir.y)/(2.*PI)) * float(totalNumberOfSides);
		int currentSide = min(int(sidePosition), totalNumberOfSides-1);
		int currentSideInBatch = currentSide%numberOfSidesInBatch;
		highp float texCoordLeft  = perSideTexCoords[currentSideInBatch][0];
		highp float texCoordRight = perSideTexCoords[currentSideInBatch][2];
		highp float deltaS = texCoordRight - texCoordLeft;
		highp float sideFraction = clamp(sidePosition-float(currentSide), 0., 1.);
		highp float s = mix(texCoordLeft, texCoordRight, sideFraction);

		highp float rawElevation = asin(viewDir.z);
		highp float elevation = rawElevation;
		if(startupLift.x < 1.5 && elevation > 0.0)
		{
			float azNorm = fract(atan(viewDir.x, viewDir.y) / (2.0 * PI));
			float secF = azNorm * 16.0;
			float secIdx = floor(secF);
			float secFrac = fract(secF);
			// Crisp discrete origami pop-up panels with sweeping mechanical cascade + slight organic stagger
			float waveOrder = mod(secIdx * 5.0 + 3.0, 16.0) / 16.0;
			float jitter = fract(sin(secIdx * 127.1 + 17.3) * 43758.5453);
			float delay = waveOrder * 0.34 + jitter * 0.18;
			float u = clamp((startupLift.x - delay) / 0.48, 0.0, 1.0);
			float theta = 0.0;
			if(u >= 1.0)
			{
				theta = 1.5707963;
			}
			else if(u > 0.0)
			{
				// Fast strut push to upright + damped rigid-cardboard rebound wobble (+11 deg -> -4 deg -> 0)
				float rise = 1.0 - pow(1.0 - min(u / 0.54, 1.0), 3.0);
				float post = max(0.0, (u - 0.42) / 0.58);
				float wobble = sin(post * 12.5) * exp(-post * 4.0) * 0.21 * smoothstep(0.32, 0.54, u);
				theta = clamp(rise * 1.5707963 + wobble, 0.0, 1.80);
			}
			float sinT = sin(theta);
			float cosT = cos(theta);
			foldCos = max(0.0, cosT);
			foldActive = sin(clamp(theta, 0.0, 1.5707963) * 2.0);
			if(sinT <= 0.015)
			{
				elevation = 1.55;
				origamiClipped = true;
			}
			else
			{
				// 3D hinged cutout ray-plane intersection + subtle perspective trapezoid tilt while unfolding
				float effElev = atan(tan(elevation) / sinT);
				float heightRatio = clamp(effElev / 0.24, 0.0, 1.0);
				float localCentered = secFrac - 0.5;
				float trapezoidScale = 1.0 / max(0.76, 1.0 - 0.22 * foldCos * heightRatio);
				float warpedLocal = localCentered * trapezoidScale;
				if(abs(warpedLocal) > 0.505)
				{
					origamiClipped = true;
				}
				else
				{
					float azShift = (warpedLocal - localCentered) / 16.0;
					s = clamp(s + azShift * float(totalNumberOfSides) * deltaS, texCoordLeft, texCoordRight);
					elevation = effElev;
					foldEdge = smoothstep(0.045, 0.0, 0.5 - abs(warpedLocal)) * foldActive;
				}
			}
		}
		highp float texCoordBottom  = perSideTexCoords[currentSideInBatch][1];
		highp float texCoordTop     = perSideTexCoords[currentSideInBatch][3];
		highp float deltaT = texCoordTop - texCoordBottom;
		highp float texCoordInUnitRange;
		if(calibrated)
		{
			if(tanMode)
			{
				highp float tanShift = tan(decorAngleShift);
				texCoordInUnitRange = (tan(elevation)-tanShift)/(tan(decorAngleShift+sideAngularHeight)-tanShift);
			}
			else
			{
				texCoordInUnitRange = (elevation-decorAngleShift)/sideAngularHeight;
			}
		}
		else
		{
			if(tanMode)
			{
				texCoordInUnitRange = (tan(elevation)-tan(decorAngleShift))/tan(sideAngularHeight);
			}
			else
			{
				texCoordInUnitRange = (tan(elevation)-sin(decorAngleShift))/sin(sideAngularHeight);
			}
		}
		highp float t = texCoordBottom + texCoordInUnitRange * deltaT;

		// The usual automatic computation of derivatives of texture coordinates
		// breaks down at the discontinuity of atan, resulting in choosing the most
		// minified mip level instead of the correct one, which looks as a seam on
		// the screen. Thus, we need to compute them in a custom way, treating atan
		// as a (continuous) multivalued function. We differentiate
		// atan(modelPosX(x,y), modelPosY(x,y)) with respect to x and y and yield
		// gradAzimuth vector.
		vec2 gradModelPosX = vec2(dFdx(modelPos.x), dFdy(modelPos.x));
		vec2 gradModelPosY = vec2(dFdx(modelPos.y), dFdy(modelPos.y));
		float texTdx = dFdx(texCoordInUnitRange) * deltaT;
		float texTdy = dFdy(texCoordInUnitRange) * deltaT;

		// Now that all dFdx/dFdy are computed, we can early return if needed.
		int lastSideInBatch = firstSideInBatch+numberOfSidesInBatch-1;
		if(currentSide < firstSideInBatch || currentSide > lastSideInBatch)
		{
			FRAG_COLOR = vec4(0);
			return;
		}
		if(s<texCoordLeft || s>texCoordRight || t<texCoordBottom || t>texCoordTop || origamiClipped)
		{
			FRAG_COLOR = vec4(0);
			return;
		}
		if(!unprojectSuccess)
		{
			FRAG_COLOR = vec4(0);
			return;
		}

		vec2 gradAzimuth   = vec2(modelPos.y*gradModelPosX.s-modelPos.x*gradModelPosY.s,
								  modelPos.y*gradModelPosX.t-modelPos.x*gradModelPosY.t)
															/
												 max(dot(modelPos.xy, modelPos.xy), 1e-12);
		vec2 texDx = vec2(gradAzimuth.s/sideAngularWidth*deltaS, texTdx);
		vec2 texDy = vec2(gradAzimuth.t/sideAngularWidth*deltaS, texTdy);
		color = sampleSideTexture(currentSide, vec2(s,t), texDx, texDy);
	}

	vec4 finalColor = color * brightness;
	if(startupLift.x < 1.5)
	{
		if(whatToRender == -2)
		{
			finalColor *= startupLift.y;
		}
		else
		{
			float rawE = max(0.0, asin(viewDir.z));
			float elevRim = smoothstep(0.0, 0.16, rawE);
			// Origami folding face catches overhead stage spotlight while tilted (foldCos > 0),
			// then snaps into crisp pitch-dark backlit silhouette when upright at 90 deg.
			float foldSheen = pow(foldCos, 1.10) * 0.34;
			float hingeGlint = exp(-rawE * 95.0) * foldCos * 0.38;
			vec3 silRgb = mix(vec3(0.010, 0.015, 0.028), vec3(0.030, 0.048, 0.082), elevRim)
				+ (foldSheen + hingeGlint + foldEdge * 0.24) * vec3(0.28, 0.44, 0.68);
			finalColor.rgb = mix(silRgb, finalColor.rgb, startupLift.y);
		}
	}
	FRAG_COLOR = finalColor;
}
)";
		ok = renderProgram->addShaderFromSourceCode(QOpenGLShader::Fragment, frag);
		if(!renderProgram->log().isEmpty())
			qWarning().noquote() << "LandscapeOldStyle: Warnings while compiling fragment shader:\n"
					     << renderProgram->log();

		if(!ok) return;

		renderProgram->bindAttributeLocation("vertex", SKY_VERTEX_ATTRIB_INDEX);

		if(!StelPainter::linkProg(renderProgram.get(), "Old-style landscape render program"))
			return;

		renderProgram->bind();
		shaderVars.mapTex                  = renderProgram->uniformLocation("mapTex");
		shaderVars.vshift                  = renderProgram->uniformLocation("vshift");
		shaderVars.tanMode                 = renderProgram->uniformLocation("tanMode");
		shaderVars.calibrated              = renderProgram->uniformLocation("calibrated");
		shaderVars.brightness              = renderProgram->uniformLocation("brightness");
		shaderVars.whatToRender            = renderProgram->uniformLocation("whatToRender");
		shaderVars.decorAngleShift         = renderProgram->uniformLocation("decorAngleShift");
		shaderVars.firstSideInBatch        = renderProgram->uniformLocation("firstSideInBatch");
		shaderVars.sidePresenceMask        = renderProgram->uniformLocation("sidePresenceMask");
		shaderVars.sideAngularHeight       = renderProgram->uniformLocation("sideAngularHeight");
		shaderVars.fogCylinderHeight       = renderProgram->uniformLocation("fogCylinderHeight");
		shaderVars.totalNumberOfSides      = renderProgram->uniformLocation("totalNumberOfSides");
		shaderVars.numberOfSidesInBatch    = renderProgram->uniformLocation("numberOfSidesInBatch");
		shaderVars.projectionMatrixInverse = renderProgram->uniformLocation("projectionMatrixInverse");
		shaderVars.startupLift             = renderProgram->uniformLocation("startupLift");
		for(unsigned n = 0; n < std::size(shaderVars.sideTexN); ++n)
		{
			shaderVars.sideTexN[n] = renderProgram->uniformLocation(("sideTex"+std::to_string(n)).c_str());
			shaderVars.perSideTexCoords[n] =
				renderProgram->uniformLocation(("perSideTexCoords["+std::to_string(n)+"]").c_str());
		}
		renderProgram->release();
	}
	if(!renderProgram || !renderProgram->isLinked())
		return;

	if (!onlyPolygon || !horizonPolygon) // Make sure to draw the regular pano when there is no polygon
	{
		auto& gl = *QOpenGLContext::currentContext()->functions();
		renderProgram->bind();
		renderProgram->setUniformValue(shaderVars.startupLift, OhosStartupChoreography::landscapeLift(), OhosStartupChoreography::landscapeIllum());
		bindVAO();

		const int firstFreeTexSampler = 0;

		gl.glEnable(GL_BLEND);
		gl.glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
		if(drawGroundFirst)
			drawGround(core, firstFreeTexSampler);
		drawDecor(core, firstFreeTexSampler, false);
		if(!drawGroundFirst)
			drawGround(core, firstFreeTexSampler);

		drawFog(core, firstFreeTexSampler);

		// Self-luminous layer (Light pollution etc). This looks striking!
		if (lightScapeBrightness>0.0f && (illumFader.getInterstate()>0.f) && core->getFlagClearSky())
		{
			gl.glBlendFunc(GL_SRC_ALPHA, GL_ONE);
			drawDecor(core, firstFreeTexSampler, true);
		}

		releaseVAO();
		gl.glDisable(GL_BLEND);
		renderProgram->release();
	}
	StelPainter painter(prj);
	drawHorizonLine(core, painter);
	drawLabels(core, &painter);
}


// Draw the horizon fog
void LandscapeOldStyle::drawFog(StelCore*const core, const int firstFreeTexSampler) const
{
	if (!core->getFlagClearSky())
		return;
	if (fogFader.getInterstate()==0.f)
		return;
	if(landFader.getInterstate()==0.f)
		return;
	if (!(core->getSkyDrawer()->getFlagHasAtmosphere()))
		return;

	const float vpos = tanMode || calibrated ? std::tan(fogAngleShift*M_PI_180f) : std::sin(fogAngleShift*M_PI_180f);
	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);

	if (calibrated) // new in V0.13: take proper care of the fog layer. This will work perfectly only for calibrated&&tanMode.
		transfo->combine(Mat4d::zrotation(-static_cast<double>(angleRotateZ+angleRotateZOffset)));

	const StelProjectorP prj = core->getProjection(transfo);

	auto& gl = *QOpenGLContext::currentContext()->functions();
	gl.glBlendFunc(GL_ONE, GL_ONE);

	const float height = calibrated ? std::tan((fogAltAngle+fogAngleShift)*M_PI_180f) - std::tan(fogAngleShift*M_PI_180f)
					: tanMode ? std::tan(fogAltAngle*M_PI_180f)
						  : std::sin(fogAltAngle*M_PI_180f);

	renderProgram->setUniformValue(shaderVars.whatToRender, -2);
	renderProgram->setUniformValue(shaderVars.fogCylinderHeight, height);
	renderProgram->setUniformValue(shaderVars.vshift, vpos);

	const float visibility = static_cast<float>(1.0 - landscapeTransparency);
	const float brightness =
		colorToShader(landFader.getInterstate()*fogFader.getInterstate()*(0.1f+0.1f*landscapeBrightness)*visibility);
	renderProgram->setUniformValue(shaderVars.brightness, brightness, brightness, brightness,
				       visibility*landFader.getInterstate());
	renderProgram->setUniformValue(shaderVars.projectionMatrixInverse, prj->getProjectionMatrix().toQMatrix().inverted());
	prj->setUnProjectUniforms(*renderProgram);

	fogTex->bind(firstFreeTexSampler);
	renderProgram->setUniformValue(shaderVars.mapTex, firstFreeTexSampler);
	gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
}

// Draw the side textures
void LandscapeOldStyle::drawDecor(StelCore*const core, const int firstFreeTexSampler, const bool drawLight) const
{
	if (landFader.getInterstate()==0.f)
		return;

	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);
	transfo->combine(Mat4d::zrotation(-static_cast<double>(angleRotateZ+angleRotateZOffset)));
	const StelProjectorP prj = core->getProjection(transfo);

	if (drawLight)
	{
		const auto brightness = colorToShader(illumFader.getInterstate()*lightScapeBrightness);
		renderProgram->setUniformValue(shaderVars.brightness,
					       brightness, brightness, brightness,
					       (1.f-landscapeTransparency)*landFader.getInterstate());
	}
	else
        {
		if (core->getFlagClearSky())
		{
			renderProgram->setUniformValue(shaderVars.brightness,
			                               colorToShader(landscapeBrightness*landscapeTint[0]),
			                               colorToShader(landscapeBrightness*landscapeTint[1]),
			                               colorToShader(landscapeBrightness*landscapeTint[2]),
			                               (1.f-landscapeTransparency)*landFader.getInterstate());
		}
		else
		{
			renderProgram->setUniformValue(shaderVars.brightness, 0, 0, 0, 1);
		}
        }

	renderProgram->setUniformValue(shaderVars.tanMode, tanMode);
	renderProgram->setUniformValue(shaderVars.calibrated, calibrated);
	renderProgram->setUniformValue(shaderVars.projectionMatrixInverse, prj->getProjectionMatrix().toQMatrix().inverted());
	renderProgram->setUniformValue(shaderVars.totalNumberOfSides, static_cast<GLint>(nbSide));
	renderProgram->setUniformValue(shaderVars.decorAngleShift, decorAngleShift*M_PI_180f);
	renderProgram->setUniformValue(shaderVars.sideAngularHeight, decorAltAngle*M_PI_180f);
	prj->setUnProjectUniforms(*renderProgram);

	auto& gl = *QOpenGLContext::currentContext()->functions();
	GLint globalSideNumber = 0, firstSideInBatch = 0;
	const GLint numberOfSidesInBatch = std::size(shaderVars.sideTexN);
	renderProgram->setUniformValue(shaderVars.numberOfSidesInBatch, numberOfSidesInBatch);
	renderProgram->setUniformValue(shaderVars.firstSideInBatch, firstSideInBatch);
	GLint sidePresenceMask = 0;
	for(unsigned repetition = 0; repetition < nbDecorRepeat; ++repetition)
	{
		for(unsigned sideN = 0; sideN < nbSide; ++sideN, ++globalSideNumber)
		{
			auto sideNumberInBatch = globalSideNumber-firstSideInBatch;
			if(sideNumberInBatch >= numberOfSidesInBatch)
			{
				if(sidePresenceMask)
				{
					renderProgram->setUniformValue(shaderVars.sidePresenceMask, sidePresenceMask);
					gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
				}

				// Start a new batch
				sidePresenceMask = 0;
				sideNumberInBatch = 0;
				firstSideInBatch += numberOfSidesInBatch;
				renderProgram->setUniformValue(shaderVars.firstSideInBatch, firstSideInBatch);
			}

			const auto& side = sides[sideN];

			const int texSampler = firstFreeTexSampler + sideNumberInBatch;
			if(drawLight)
			{
				if(side.tex_illum)
				{
					side.tex_illum->bind(texSampler);
					sidePresenceMask |= 1u<<sideNumberInBatch;
					renderProgram->setUniformValue(shaderVars.sideTexN[sideNumberInBatch], texSampler);
				}
			}
			else
			{
				side.tex->bind(texSampler);
				sidePresenceMask |= 1u<<sideNumberInBatch;
				renderProgram->setUniformValue(shaderVars.sideTexN[sideNumberInBatch], texSampler);
			}

			renderProgram->setUniformValue(shaderVars.perSideTexCoords[sideNumberInBatch],
						       side.texCoords[0], side.texCoords[1],
						       side.texCoords[2], side.texCoords[3]);
			renderProgram->setUniformValue(shaderVars.whatToRender, 0);
		}
	}
	// Draw the rest
	if(sidePresenceMask)
	{
		renderProgram->setUniformValue(shaderVars.sidePresenceMask, sidePresenceMask);
		gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
	}
}

// Draw the ground, assuming full-screen-quad VAO is bound and the common uniforms are configured
void LandscapeOldStyle::drawGround(StelCore*const core, const int firstFreeTexSampler) const
{
	if (landFader.getInterstate()==0.f)
		return;

	if (!groundTex)
	{
		qWarning() << "LandscapeOldStyle groundTex is invalid!";
		return;
	}

	const float vshift = (tanMode || calibrated) ? std::tan(groundAngleShift) : std::sin(groundAngleShift);
	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);
	transfo->combine(Mat4d::zrotation(groundAngleRotateZ-static_cast<double>(angleRotateZOffset)));
	const StelProjectorP prj = core->getProjection(transfo);

	auto& gl = *QOpenGLContext::currentContext()->functions();

	renderProgram->setUniformValue(shaderVars.whatToRender, -1);
	const int texSampler = firstFreeTexSampler;
	groundTex->bind(texSampler);
	renderProgram->setUniformValue(shaderVars.mapTex, texSampler);
	renderProgram->setUniformValue(shaderVars.vshift, vshift);
	renderProgram->setUniformValue(shaderVars.projectionMatrixInverse, prj->getProjectionMatrix().toQMatrix().inverted());
	if (core->getFlagClearSky())
	{
		renderProgram->setUniformValue(shaderVars.brightness,
		                               colorToShader(landscapeBrightness*landscapeTint[0]),
		                               colorToShader(landscapeBrightness*landscapeTint[1]),
		                               colorToShader(landscapeBrightness*landscapeTint[2]),
		                               (1.f-landscapeTransparency)*landFader.getInterstate());
	}
	else
	{
		renderProgram->setUniformValue(shaderVars.brightness, 0, 0, 0, 1);
	}
	prj->setUnProjectUniforms(*renderProgram);
	gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
}

void LandscapeOldStyle::drawLowGL(StelCore* core, bool onlyPolygon)
{
	if (!validLandscape)
		return;

	StelPainter painter(core->getProjection(StelCore::FrameAltAz, StelCore::RefractionOff));
	painter.setBlending(true);
	painter.setCullFace(true);

	if (!onlyPolygon || !horizonPolygon) // Make sure to draw the regular pano when there is no polygon
	{
#ifdef GL_MULTISAMPLE
		const auto gl = painter.glFuncs();
		if (multisamplingEnabled_)
			gl->glEnable(GL_MULTISAMPLE);
#endif

		if (drawGroundFirst)
			drawGroundLowGL(core, painter);
		drawDecorLowGL(core, painter, false);
		if (!drawGroundFirst)
			drawGroundLowGL(core, painter);
		drawFogLowGL(core, painter);

		// Self-luminous layer (Light pollution etc). This looks striking!
		if (lightScapeBrightness>0.0f && (illumFader.getInterstate()>0.f))
		{
			painter.setBlending(true, GL_SRC_ALPHA, GL_ONE);
			drawDecorLowGL(core, painter, true);
		}

#ifdef GL_MULTISAMPLE
		if (multisamplingEnabled_)
			gl->glDisable(GL_MULTISAMPLE);
#endif
	}
	drawHorizonLine(core, painter);
	drawLabels(core, &painter);
}


// Draw the horizon fog
void LandscapeOldStyle::drawFogLowGL(StelCore* core, StelPainter& sPainter) const
{
	if (fogFader.getInterstate()==0.f)
		return;
	if(landFader.getInterstate()==0.f)
		return;
	if (!(core->getSkyDrawer()->getFlagHasAtmosphere()))
		return;

	const float vpos = static_cast<float>(radius) * ((tanMode||calibrated) ? std::tan(fogAngleShift*M_PI_180f) : std::sin(fogAngleShift*M_PI_180f));
	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);

	if (calibrated) // new in V0.13: take proper care of the fog layer. This will work perfectly only for calibrated&&tanMode.
		transfo->combine(Mat4d::zrotation(-static_cast<double>(angleRotateZ+angleRotateZOffset)));

	transfo->combine(Mat4d::translation(Vec3d(0.,0.,static_cast<double>(vpos))));
	sPainter.setProjector(core->getProjection(transfo));
	sPainter.setBlending(true, GL_ONE, GL_ONE);
	const float visibility = static_cast<float>(1.0 - landscapeTransparency);
	sPainter.setColor(Vec3f(landFader.getInterstate()*fogFader.getInterstate()*(0.1f+0.1f*landscapeBrightness)*visibility),
			  visibility*landFader.getInterstate());
	fogTex->bind();
	const double height = radius * static_cast<double>(calibrated?
				(std::tan((fogAltAngle+fogAngleShift)*M_PI_180f) - std::tan(fogAngleShift*M_PI_180f))
				: ((tanMode) ? std::tan(fogAltAngle*M_PI_180f) : std::sin(fogAltAngle*M_PI_180f)));
	sPainter.sCylinder(radius, height, 64, 1);
	sPainter.setBlending(true);
}

// Draw the side textures
void LandscapeOldStyle::drawDecorLowGL(StelCore* core, StelPainter& sPainter, const bool drawLight) const
{
	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);
	transfo->combine(Mat4d::zrotation(-static_cast<double>(angleRotateZ+angleRotateZOffset)));
	sPainter.setProjector(core->getProjection(transfo));

	if (landFader.getInterstate()==0.f)
		return;
	if (drawLight)
		sPainter.setColor(Vec3f(illumFader.getInterstate()*lightScapeBrightness),
				  (1.f-landscapeTransparency)*landFader.getInterstate());
	else
		sPainter.setColor(Vec3f(landscapeBrightness), (1.f-landscapeTransparency)*landFader.getInterstate());

	for (const auto& side : precomputedSides)
	{
		if (side.light==drawLight)
		{
			side.tex->bind();
			sPainter.drawSphericalTriangles(side.arr, true, false, nullptr, false);
		}
	}
}

// Draw the ground
void LandscapeOldStyle::drawGroundLowGL(StelCore* core, StelPainter& sPainter) const
{
	if (landFader.getInterstate()==0.f)
		return;
	const float vshift = static_cast<float>(radius) * ((tanMode || calibrated) ? std::tan(groundAngleShift)
							   			   : std::sin(groundAngleShift));
	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);
	transfo->combine(Mat4d::zrotation(groundAngleRotateZ-static_cast<double>(angleRotateZOffset)) *
			  Mat4d::translation(Vec3d(0,0,static_cast<double>(vshift))));

	sPainter.setProjector(core->getProjection(transfo));
	sPainter.setColor(landscapeBrightness, landscapeBrightness, landscapeBrightness,
			  (1.f-landscapeTransparency)*landFader.getInterstate());

	if(groundTex.isNull())
	{
		qWarning()<<"LandscapeOldStyle groundTex is invalid!";
	}
	else
	{
		groundTex->bind();
	}
	StelVertexArray va(static_cast<const QVector<Vec3d> >(groundVertexArr), StelVertexArray::Triangles,
			   static_cast<const QVector<Vec2f> >(groundTexCoordArr));

	sPainter.drawStelVertexArray(va, true);
}

float LandscapeOldStyle::getOpacity(Vec3d azalt) const
{
	if(!validLandscape) return (azalt[2]>0.0 ? 0.0f : 1.0f);

	if (angleRotateZOffset!=0.0f)
		azalt.transfo4d(Mat4d::zrotation(static_cast<double>(angleRotateZOffset)));

	// in case we also have a horizon polygon defined, this is trivial and fast.
	if (horizonPolygon)
	{
		if (horizonPolygon->contains(azalt)) return 1.0f; else return 0.0f;
	}
	// Else, sample the images...
	float az, alt_rad;
	StelUtils::rectToSphe(&az, &alt_rad, azalt);

	if (alt_rad < decorAngleShift*M_PI_180f) return 1.0f; // below decor, i.e. certainly opaque ground.
	if (alt_rad > (decorAltAngle+decorAngleShift)*M_PI_180f) return 0.0f; // above decor, i.e. certainly free sky.
	if (!calibrated) // the result of this function has no real use here: just complain and return result for math. horizon.
	{
		static QString lastLandscapeName;
		if (lastLandscapeName != name)
		{
			qWarning() << "Dubious result: Landscape " << name
				   << " not calibrated. Opacity test represents mathematical horizon only.";
			lastLandscapeName=name;
		}
		return (azalt[2] > 0 ? 0.0f : 1.0f);
	}
	az = (M_PIf-az) / M_PIf;                             //  0..2 = N.E.S.W.N
	// we go to 0..1 domain, it's easier to think.
	const float xShift=angleRotateZ /(2.0f*M_PIf); // shift value in -1..1 domain
	Q_ASSERT(xShift >= -1.0f);
	Q_ASSERT(xShift <=  1.0f);
	float az_phot=az*0.5f - 0.25f - xShift;      // The 0.25 is caused by regular pano left edge being East. The xShift compensates any configured angleRotateZ
	az_phot=fmodf(az_phot, 1.0f);
	if (az_phot<0) az_phot+=1.0f;                                //  0..1 = image-X for a non-repeating pano photo
	float az_panel =  nbSide*nbDecorRepeat * az_phot; // azimuth in "panel space". Ex for nbS=4, nbDR=3: [0..[12, say 11.4
	float x_in_panel=fmodf(az_panel, 1.0f);
	int currentSide = static_cast<int>(std::floor(fmodf(az_panel, nbSide)));
	Q_ASSERT(currentSide>=0);
	Q_ASSERT(currentSide<static_cast<int>(nbSideTexs));
	if (sidesImages[currentSide]->isNull()) return 0.0f; // can happen if image is misconfigured and failed to load.
	int x= static_cast<int>(sides[currentSide].texCoords[0] + x_in_panel*(sides[currentSide].texCoords[2]-sides[currentSide].texCoords[0]))
			* sidesImages[currentSide]->width(); // pixel X from left.

	// QImage has pixel 0/0 in top left corner. We must find image Y for optionally cropped images.
	// It should no longer be possible that sample position is outside cropped texture. in this case, assert(0) but again assume full transparency and exit early.

	float y_img_1; // y of the sampled altitude in 0..1 visible image height from bottom
	if (tanMode)
	{
		const float tanAlt=std::tan(alt_rad);
		const float tanTop=std::tan((decorAltAngle+decorAngleShift)*M_PI_180f);
		const float tanBot=std::tan(decorAngleShift*M_PI_180f);
		y_img_1=(tanAlt-tanBot)/(tanTop-tanBot); // Y position 0..1 in visible image height from bottom
	}
	else
	{ // adapted from spherical...
		const float alt_pm1 = 2.0f * alt_rad  / M_PIf;  // sampled altitude, -1...+1 linear in altitude angle
		const float img_top_pm1 = 1.0f-( (90.0f-decorAltAngle-decorAngleShift) / 90.0f); // the top line in -1..+1 (angular)
		if (alt_pm1>img_top_pm1) { Q_ASSERT(0); return 0.0f; } // should have been caught above with alt_rad tests
		const float img_bot_pm1 = 1.0f-((90.0f-decorAngleShift) / 90.0f); // the bottom line in -1..+1 (angular)
		if (alt_pm1<img_bot_pm1) { Q_ASSERT(0); return 1.0f; } // should have been caught above with alt_rad tests

		y_img_1=(alt_pm1-img_bot_pm1)/(img_top_pm1-img_bot_pm1); // the sampled altitude in 0..1 visible image height from bottom
		Q_ASSERT(y_img_1<=1.f);
		Q_ASSERT(y_img_1>=0.f);
	}
	// x0/y0 is lower left, x1/y1 upper right corner.
	float y_baseImg_1 = sides[currentSide].texCoords[1]+ y_img_1*(sides[currentSide].texCoords[3]-sides[currentSide].texCoords[1]);
	int y=static_cast<int>((1.0f-y_baseImg_1)*static_cast<float>(sidesImages[currentSide]->height())); // pixel Y from top.
	QRgb pixVal=sidesImages[currentSide]->pixel(x, y);
/*
#ifndef NDEBUG
	// GZ: please leave the comment available for further development!
	qDebug() << "Oldstyle Landscape sampling: az=" << az*180.0 << "° alt=" << alt_rad*180.0f/M_PI
			 << "°, xShift[-1..+1]=" << xShift << " az_phot[0..1]=" << az_phot
			 << " --> current side panel " << currentSide
			 << ", w=" << sidesImages[currentSide]->width() << " h=" << sidesImages[currentSide]->height()
			 << " --> x:" << x << " y:" << y << " alpha:" << qAlpha(pixVal)/255.0f;
#endif
*/
	return qAlpha(pixVal)/255.0f;
}

////////////////////////////////////////////////////////////////////////////////////////////////////

LandscapePolygonal::LandscapePolygonal(float _radius) : Landscape(_radius)
{
	memorySize=(sizeof(LandscapePolygonal));
}

LandscapePolygonal::~LandscapePolygonal()
{
	landscapeLabels.clear();
}

void LandscapePolygonal::load(const QSettings& landscapeIni, const QString& landscapeId)
{
	// loading the polygon has been moved to Landscape::loadCommon(), so
	// that all Landscape classes can use a polygon line.
	loadCommon(landscapeIni, landscapeId);
	const QString type = landscapeIni.value("landscape/type").toString();
	if(type != "polygonal")
	{
		qWarning() << "Landscape type mismatch for landscape "
			   << landscapeId << ", expected polygonal, found "
			   << type << ".  No landscape in use.\n";
		validLandscape = false;
		return;
	}
	if (horizonPolygon.isNull())
	{
		qWarning() << "Landscape " << landscapeId
			   << " does not declare a valid polygonal_horizon_list.  No landscape in use.\n";
		validLandscape = false;
		return;
	}
	groundColor=Vec3f( landscapeIni.value("landscape/ground_color", "0,0,0" ).toString() );
	//flagDrawInFront=landscapeIni.value("landscape/draw_in_foreground", false).toBool(); // manually configured override for a polygonal line plotted into the foreground.
	validLandscape = true;  // assume ok...
	//qDebug() << "PolygonalLandscape" << landscapeId << "loaded, mem size:" << getMemorySize();
}

void LandscapePolygonal::draw(StelCore* core, bool onlyPolygon)
{
	if(!validLandscape) return;
	if(landFader.getInterstate()==0.f) return;

	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);
	transfo->combine(Mat4d::zrotation(-static_cast<double>(angleRotateZOffset)));
	const StelProjectorP prj = core->getProjection(transfo);
	StelPainter sPainter(prj);

	// Normal transparency mode for the transition blending
	sPainter.setBlending(true);
	sPainter.setCullFace(true);

	if (!onlyPolygon) // The only useful application of the onlyPolygon is a demo which does not fill the polygon
        {
		if (core->getFlagClearSky())
		{
			sPainter.setColor(landscapeBrightness*groundColor[0]*landscapeTint[0],
			                  landscapeBrightness*groundColor[1]*landscapeTint[1],
			                  landscapeBrightness*groundColor[2]*landscapeTint[2],
			                  (1.f-landscapeTransparency)*landFader.getInterstate());
		}
		else
		{
			sPainter.setColor(0, 0, 0, 1);
		}

#ifdef GL_MULTISAMPLE
		const auto gl = sPainter.glFuncs();
		if (multisamplingEnabled_)
			gl->glEnable(GL_MULTISAMPLE);
#endif

		sPainter.drawSphericalRegion(horizonPolygon.data(), StelPainter::SphericalPolygonDrawModeFill);

#ifdef GL_MULTISAMPLE
		if (multisamplingEnabled_)
			gl->glDisable(GL_MULTISAMPLE);
#endif
	}

	if (core->getFlagClearSky())
	{
		drawHorizonLine(core, sPainter);
		drawLabels(core, &sPainter);
	}
}

float LandscapePolygonal::getOpacity(Vec3d azalt) const
{
	if(!validLandscape) return (azalt[2]>0.0 ? 0.0f : 1.0f);
	if (angleRotateZOffset!=0.0f)
		azalt.transfo4d(Mat4d::zrotation(static_cast<double>(angleRotateZOffset)));

	if (horizonPolygon->contains(azalt)) return 1.0f; else return 0.0f;
}

void LandscapePolygonal::setGroundColor(const Vec3f &color)
{
	groundColor=color;
}

////////////////////////////////////////////////////////////////////////////////////////
// LandscapeFisheye
//

LandscapeFisheye::LandscapeFisheye(float _radius)
	: Landscape(_radius)
	, mapTex(StelTextureSP())
	, mapTexFog(StelTextureSP())
	, mapTexIllum(StelTextureSP())
	, mapImage(nullptr)
	, texFov(360.)
	, shaderVars()
{
	memorySize=sizeof(LandscapeFisheye);
}

LandscapeFisheye::~LandscapeFisheye()
{
	if (mapImage) delete mapImage;
	landscapeLabels.clear();
}

void LandscapeFisheye::load(const QSettings& landscapeIni, const QString& landscapeId)
{
	loadCommon(landscapeIni, landscapeId);

	QString type = landscapeIni.value("landscape/type").toString();
	if(type != "fisheye")
	{
		qWarning() << "Landscape type mismatch for landscape "<< landscapeId
			   << ", expected fisheye, found " << type << ".  No landscape in use.\n";
		validLandscape = false;
		return;
	}
	create(name,
	       landscapeIni.value("landscape/texturefov", 360).toFloat(),
	       getTexturePath(landscapeIni.value("landscape/maptex").toString(), landscapeId),
	       getTexturePath(landscapeIni.value("landscape/maptex_fog").toString(), landscapeId),
	       getTexturePath(landscapeIni.value("landscape/maptex_illum").toString(), landscapeId),
	       landscapeIni.value("landscape/angle_rotatez", 0.f).toFloat());
	//qDebug() << "FisheyeLandscape" << landscapeId << "loaded, mem size:" << memorySize;
}


void LandscapeFisheye::create(const QString _name, float _texturefov, const QString& _maptex,
			      const QString &_maptexFog, const QString& _maptexIllum, const float _angleRotateZ)
{
	// qDebug() << _name << " " << _fullpath << " " << _maptex << " " << _texturefov;
	validLandscape = true;  // assume ok...
	name = _name;
	texFov = _texturefov*M_PI_180f;
	angleRotateZ = _angleRotateZ*M_PI_180f;

	auto& texMan = StelApp::getInstance().getTextureManager();
	if (!horizonPolygon)
	{
		mapImage = new QImage(_maptex);
		memorySize+=(mapImage->sizeInBytes());
		if (mapImage->isNull())
			qWarning() << "Null image in Landscape" << _name << "- cannot load" << _maptex;
	}
	mapTex = texMan.createTexture(_maptex, StelTexture::Params().enableMipmapGen());
	memorySize+=mapTex->getGlSize();

	if (_maptexIllum.length() && (!_maptexIllum.endsWith("/")))
	{
		mapTexIllum = texMan.createTexture(_maptexIllum, StelTexture::Params().enableMipmapGen());
		if (mapTexIllum)
			memorySize+=mapTexIllum->getGlSize();
	}
	if (_maptexFog.length() && (!_maptexFog.endsWith("/")))
	{
		mapTexFog = texMan.createTexture(_maptexFog, StelTexture::Params().enableMipmapGen());
		if (mapTexFog)
			memorySize+=mapTexFog->getGlSize();
	}
}


void LandscapeFisheye::draw(StelCore* core, bool onlyPolygon)
{
	if(!initialized) initGL();
	if(!validLandscape) return;
	if(landFader.getInterstate()==0.f) return;

	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);
	transfo->combine(Mat4d::zrotation(-static_cast<double>(angleRotateZ+angleRotateZOffset)));
	const StelProjectorP prj = core->getProjection(transfo);

	if(!renderProgram || !prevProjector || !prj->isSameProjection(*prevProjector))
	{
		renderProgram.reset(new QOpenGLShaderProgram);
		prevProjector = prj;

		const auto vert =
			StelOpenGL::globalShaderPrefix(StelOpenGL::VERTEX_SHADER) +
			R"(
ATTRIBUTE highp vec3 vertex;
VARYING highp vec3 ndcPos;
void main()
{
	gl_Position = vec4(vertex, 1.);
	ndcPos = vertex;
}
)";
		bool ok = renderProgram->addShaderFromSourceCode(QOpenGLShader::Vertex, vert);
		if(!renderProgram->log().isEmpty())
			qWarning().noquote() << "LandscapeFisheye: Warnings while compiling vertex shader:\n"
					     << renderProgram->log();
		if(!ok) return;

		const auto frag =
			StelOpenGL::globalShaderPrefix(StelOpenGL::FRAGMENT_SHADER) +
			prj->getUnProjectShader() +
			R"(
VARYING highp vec3 ndcPos;
uniform sampler2D mapTex;
uniform mat4 projectionMatrixInverse;
uniform float texFov;
uniform vec4 brightness;
uniform vec2 startupLift;
void main(void)
{
	const float PI = 3.14159265;
	vec4 winPos = projectionMatrixInverse * vec4(ndcPos, 1);
	bool unprojectSuccess = false;
	vec3 modelPos = unProject(winPos.x, winPos.y, unprojectSuccess).xyz;
	// First we must compute the derivatives of texture coordinates, and only
	// then decide whether we want to display the !unprojectSuccess case.

	modelPos = normalize(modelPos);
	float modelZenithAngle = acos(modelPos.z);
	float fishElev = 0.5 * PI - modelZenithAngle;
	if(startupLift.x < 1.5 && fishElev > 0.0)
	{
		float azNorm = fract(atan(modelPos.x, modelPos.y) / (2.0 * PI));
		float secF = azNorm * 20.0;
		float secIdx = floor(secF);
		float secFrac = fract(secF);
		float delay0 = fract(sin(secIdx * 127.1 + 17.3) * 43758.5453) * 0.46;
		float delay1 = fract(sin(mod(secIdx + 1.0, 20.0) * 127.1 + 17.3) * 43758.5453) * 0.46;
		float u0 = clamp((startupLift.x - delay0) / 0.48, 0.0, 1.0);
		float u1 = clamp((startupLift.x - delay1) / 0.48, 0.0, 1.0);
		float t0 = u0 - 1.0;
		float lift0 = u0 <= 0.0 ? 0.0 : (1.0 + 2.65 * t0 * t0 * t0 + 1.65 * t0 * t0);
		float t1 = u1 - 1.0;
		float lift1 = u1 <= 0.0 ? 0.0 : (1.0 + 2.65 * t1 * t1 * t1 + 1.65 * t1 * t1);
		float sectorLift = mix(lift0, lift1, smoothstep(0.90, 1.0, secFrac));
		float effElev = sectorLift <= 0.002 ? 1.55 : (fishElev / sectorLift);
		modelZenithAngle = 0.5 * PI - effElev;
	}

	float r = min(modelZenithAngle / texFov, 0.5);
	vec2 posFromCenter = dot(modelPos,modelPos)==0. ? vec2(0) : r*normalize(modelPos.yx);
	vec2 texc = posFromCenter+vec2(0.5);

	vec4 color = texture2D(mapTex, texc);

	// This "early" return must be done *after* derivatives of
	// texture coordinates are computed above (indirectly by texture2D()).
	if(!unprojectSuccess)
	{
		FRAG_COLOR = vec4(0);
		return;
	}
	vec4 fishFinal = color * brightness;
	if(startupLift.x < 1.5)
	{
		float elevRim = smoothstep(0.0, 0.16, max(0.0, fishElev));
		vec3 silRgb = mix(vec3(0.012, 0.018, 0.032), vec3(0.036, 0.056, 0.095), elevRim);
		fishFinal.rgb = mix(silRgb, fishFinal.rgb, startupLift.y);
	}
	FRAG_COLOR = fishFinal;
}
)";
		ok = renderProgram->addShaderFromSourceCode(QOpenGLShader::Fragment, frag);
		if(!renderProgram->log().isEmpty())
			qWarning().noquote() << "LandscapeFisheye: Warnings while compiling fragment shader:\n" << renderProgram->log();

		if(!ok) return;

		renderProgram->bindAttributeLocation("vertex", SKY_VERTEX_ATTRIB_INDEX);

		if(!StelPainter::linkProg(renderProgram.get(), "Fisheye landscape render program"))
			return;

		renderProgram->bind();
		shaderVars.texFov           = renderProgram->uniformLocation("texFov");
		shaderVars.mapTex           = renderProgram->uniformLocation("mapTex");
		shaderVars.brightness       = renderProgram->uniformLocation("brightness");
		shaderVars.projectionMatrixInverse = renderProgram->uniformLocation("projectionMatrixInverse");
		shaderVars.startupLift      = renderProgram->uniformLocation("startupLift");
		renderProgram->release();
	}
	if(!renderProgram || !renderProgram->isLinked())
		return;

	if (!onlyPolygon || !horizonPolygon) // Make sure to draw the regular pano when there is no polygon
	{
		auto& gl = *QOpenGLContext::currentContext()->functions();
		renderProgram->bind();
		const float visibility = static_cast<float>(1.0 - landscapeTransparency);
		if (core->getFlagClearSky())
		{
			renderProgram->setUniformValue(shaderVars.brightness,
			                               colorToShader(landscapeBrightness*landscapeTint[0]),
			                               colorToShader(landscapeBrightness*landscapeTint[1]),
			                               colorToShader(landscapeBrightness*landscapeTint[2]),
			                               visibility*landFader.getInterstate());
		}
		else
		{
			renderProgram->setUniformValue(shaderVars.brightness, 0.f, 0.f, 0.f, visibility*landFader.getInterstate());
		}

		const int mainTexSampler = 0;
		mapTex->bind(mainTexSampler);
		renderProgram->setUniformValue(shaderVars.mapTex, mainTexSampler);
		renderProgram->setUniformValue(shaderVars.texFov, texFov);
		renderProgram->setUniformValue(shaderVars.projectionMatrixInverse,
					       prj->getProjectionMatrix().toQMatrix().inverted());
		renderProgram->setUniformValue(shaderVars.startupLift, OhosStartupChoreography::landscapeLift(), OhosStartupChoreography::landscapeIllum());
		prj->setUnProjectUniforms(*renderProgram);

		gl.glEnable(GL_BLEND);
		gl.glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
		bindVAO();

		gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

		// NEW since 0.13: Fog also for fisheye...
		if ((mapTexFog) && (core->getSkyDrawer()->getFlagHasAtmosphere()) && core->getFlagClearSky())
		{
			gl.glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_COLOR);
			const float brightness =
				colorToShader(landFader.getInterstate()*fogFader.getInterstate()*(0.1f+0.1f*landscapeBrightness)*visibility);

			renderProgram->setUniformValue(shaderVars.brightness, brightness, brightness, brightness,
						       visibility*landFader.getInterstate());
			mapTexFog->bind();
			gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
		}

		if (mapTexIllum && lightScapeBrightness>0.0f && (illumFader.getInterstate()>0.f) && core->getFlagClearSky())
		{
			gl.glBlendFunc(GL_SRC_ALPHA, GL_ONE);
			const float brightness = colorToShader(lightScapeBrightness*illumFader.getInterstate()*visibility);
			renderProgram->setUniformValue(shaderVars.brightness, brightness, brightness, brightness,
						       visibility*landFader.getInterstate());
			mapTexIllum->bind();
			gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
		}

		releaseVAO();
		gl.glDisable(GL_BLEND);
		renderProgram->release();
	}

	StelPainter painter(prj);
	drawHorizonLine(core, painter);
	drawLabels(core, &painter);
}

float LandscapeFisheye::getOpacity(Vec3d azalt) const
{
	if(!validLandscape || (!horizonPolygon && (!mapImage || mapImage->isNull())))
		return (azalt[2]>0.0 ? 0.0f : 1.0f); // can happen if image is misconfigured and failed to load.

	if (angleRotateZOffset!=0.0f)
		azalt.transfo4d(Mat4d::zrotation(static_cast<double>(angleRotateZOffset)));

	// in case we also have a horizon polygon defined, this is trivial and fast.
	if (horizonPolygon)
	{
		if (horizonPolygon->contains(azalt)) return 1.0f; else return 0.0f;
	}
	// Else, sample the image...
	float az, alt_rad;
	StelUtils::rectToSphe(&az, &alt_rad, azalt);

	// QImage has pixel 0/0 in top left corner.
	// The texture is taken from the center circle in the square texture.
	// It is possible that sample position is outside. in this case, assume full opacity and exit early.
	if (M_PI_2f-alt_rad > texFov/2.0f ) return 1.0f; // outside fov, in the clamped texture zone: always opaque.

	float radius=(M_PI_2f-alt_rad)*2.0f/texFov; // radius in units of mapImage.height/2

	az = (M_PIf-az) - static_cast<float>(angleRotateZ); // 0..+2pi -angleRotateZ, real azimuth. NESW
	//  The texture map has south on top, east at right (if anglerotateZ=0)
	int x= static_cast<int>(mapImage->height()/2*(1 + radius*std::sin(az)));
	int y= static_cast<int>(mapImage->height()/2*(1 + radius*std::cos(az)));

	QRgb pixVal=mapImage->pixel(x, y);
/*
#ifndef NDEBUG
	// GZ: please leave the comment available for further development!
	qDebug() << "Landscape sampling: az=" << (az+angleRotateZ)/M_PI*180.0f << "° alt=" << alt_rad/M_PI*180.f
			 << "°, w=" << mapImage->width() << " h=" << mapImage->height()
			 << " --> x:" << x << " y:" << y << " alpha:" << qAlpha(pixVal)/255.0f;
#endif
*/
	return qAlpha(pixVal)/255.0f;
}
/////////////////////////////////////////////////////////////////////////////////////////////////
// spherical panoramas

LandscapeSpherical::LandscapeSpherical(float _radius)
	: Landscape(_radius)
	, mapTex(StelTextureSP())
	, mapTexFog(StelTextureSP())
	, mapTexIllum(StelTextureSP())
	, bottomCap(Vec3d(0.0,0.0,-1.0), 0.0)
	, mapTexTop(0.)
	, mapTexBottom(0.)
	, fogTexTop(0.)
	, fogTexBottom(0.)
	, illumTexTop(0.)
	, illumTexBottom(0.)
	, mapImage(nullptr)
	, bottomCapColor(-1.0f, 0.0f, 0.0f)
	, shaderVars()
{
	memorySize=sizeof(LandscapeSpherical);
}

LandscapeSpherical::~LandscapeSpherical()
{
	if (mapImage) delete mapImage;
	landscapeLabels.clear();
}

void LandscapeSpherical::load(const QSettings& landscapeIni, const QString& landscapeId)
{
	loadCommon(landscapeIni, landscapeId);
//	if (horizonPolygon)
//		qDebug() << "This landscape, " << landscapeId << ", has a polygon defined!" ;
//	else
//		qDebug() << "This landscape, " << landscapeId << ", has no polygon defined!" ;

	QString type = landscapeIni.value("landscape/type").toString();
	if (type != "spherical")
	{
		qWarning() << "Landscape type mismatch for landscape "<< landscapeId
			   << ", expected spherical, found " << type
			   << ".  No landscape in use.\n";
		validLandscape = false;
		return;
	}

	create(name,
	       getTexturePath(landscapeIni.value("landscape/maptex").toString(), landscapeId),
	       getTexturePath(landscapeIni.value("landscape/maptex_fog").toString(), landscapeId),
	       getTexturePath(landscapeIni.value("landscape/maptex_illum").toString(), landscapeId),
	       landscapeIni.value("landscape/angle_rotatez"      ,   0.f).toFloat(),
	       landscapeIni.value("landscape/maptex_top"         ,  90.f).toFloat(),
	       landscapeIni.value("landscape/maptex_bottom"      , -90.f).toFloat(),
	       landscapeIni.value("landscape/maptex_fog_top"     ,  90.f).toFloat(),
	       landscapeIni.value("landscape/maptex_fog_bottom"  , -90.f).toFloat(),
	       landscapeIni.value("landscape/maptex_illum_top"   ,  90.f).toFloat(),
	       landscapeIni.value("landscape/maptex_illum_bottom", -90.f).toFloat(),
	       Vec3f(landscapeIni.value("landscape/bottom_cap_color", "-1.0,0.0,0.0").toString()));
	//qDebug() << "SphericalLandscape" << landscapeId << "loaded, mem size:" << memorySize;
}


//// create a spherical landscape from basic parameters (no ini file needed)
void LandscapeSpherical::create(const QString _name, const QString& _maptex, const QString& _maptexFog, const QString& _maptexIllum,
				const float _angleRotateZ,
				const float _mapTexTop, const float _mapTexBottom,
				const float _fogTexTop, const float _fogTexBottom,
				const float _illumTexTop, const float _illumTexBottom, const Vec3f _bottomCapColor)
{
	//qDebug() << "LandscapeSpherical::create():"<< _name << " : " << _maptex << " : " << _maptexFog << " : " << _maptexIllum << " : " << _angleRotateZ;
	validLandscape = true;  // assume ok...
	name = _name;
	angleRotateZ  = _angleRotateZ         *M_PI_180f; // Defined in ini --> internal prg value
	mapTexTop     = (90.f-_mapTexTop)     *M_PI_180f; // top     90     -->   0
	mapTexBottom  = (90.f-_mapTexBottom)  *M_PI_180f; // bottom -90     -->  pi
	fogTexTop     = (90.f-_fogTexTop)     *M_PI_180f;
	fogTexBottom  = (90.f-_fogTexBottom)  *M_PI_180f;
	illumTexTop   = (90.f-_illumTexTop)   *M_PI_180f;
	illumTexBottom= (90.f-_illumTexBottom)*M_PI_180f;
	if (!horizonPolygon)
	{
		mapImage = new QImage(_maptex);
		memorySize+=(mapImage->sizeInBytes());
		if (mapImage->isNull())
			qWarning() << "Null image in Landscape" << _name << "- cannot load" << _maptex;
	}

	auto& gl = *QOpenGLContext::currentContext()->functions();
	auto& texMan = StelApp::getInstance().getTextureManager();

	mapTex = texMan.createTexture(_maptex, StelTexture::Params().enableMipmapGen());
	memorySize+=mapTex->getGlSize();
	mapTex->bind(0);
	gl.glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
	if(!StelOpenGL::globalShaderPrefix(StelOpenGL::FRAGMENT_SHADER).contains("textureGrad_SUPPORTED"))
	{
		// Avoid mip mapping when we can't supply custom dFdx/dFdy to texture sampler.
		// The noise that may appear due to linear filter is must less distracting than
		// the seam that will appear due to wrong mip level computed from
		// default-computed derivatives.
		gl.glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
	}
	mapTex->release();

	if (_maptexIllum.length() && (!_maptexIllum.endsWith("/")))
	{
		mapTexIllum = texMan.createTexture(_maptexIllum, StelTexture::Params().enableMipmapGen());
		if (mapTexIllum)
		{
			memorySize+=mapTexIllum->getGlSize();
			mapTexIllum->bind(0);
			gl.glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
			mapTexIllum->release();
		}
	}
	if (_maptexFog.length() && (!_maptexFog.endsWith("/")))
	{
		mapTexFog = texMan.createTexture(_maptexFog, StelTexture::Params().enableMipmapGen());
		if (mapTexFog)
		{
			memorySize+=mapTexFog->getGlSize();
			mapTexFog->bind(0);
			gl.glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
			mapTexFog->release();
		}
	}

	// Add a bottom cap in case of maptex_bottom.
	if ((mapTexBottom>-90.f*M_PI_180f) && (_bottomCapColor != Vec3f(-1.0f, 0.0f, 0.0f)))
	{
		bottomCap = SphericalCap(Vec3d(0.0, 0.0, -1.0), cos(M_PI-static_cast<double>(mapTexBottom)));
		bottomCapColor = _bottomCapColor;
	}
}

void LandscapeSpherical::draw(StelCore* core, bool onlyPolygon)
{
	if(!initialized) initGL();
	if(!validLandscape) return;
	if(landFader.getInterstate()==0.f) return;

	StelProjector::ModelViewTranformP transfo = core->getAltAzModelViewTransform(StelCore::RefractionOff);
	transfo->combine(Mat4d::zrotation(-(static_cast<double>(angleRotateZ+angleRotateZOffset))));
	const StelProjectorP prj = core->getProjection(transfo);

	if(!renderProgram || !prevProjector || !prj->isSameProjection(*prevProjector))
	{
		renderProgram.reset(new QOpenGLShaderProgram);
		prevProjector = prj;

		const auto vert =
			StelOpenGL::globalShaderPrefix(StelOpenGL::VERTEX_SHADER) +
			R"(
ATTRIBUTE highp vec3 vertex;
VARYING highp vec3 ndcPos;
void main()
{
	gl_Position = vec4(vertex, 1.);
	ndcPos = vertex;
}
)";
		bool ok = renderProgram->addShaderFromSourceCode(QOpenGLShader::Vertex, vert);
		if(!renderProgram->log().isEmpty())
			qWarning().noquote() << "LandscapeSpherical: Warnings while compiling vertex shader:\n"
					     << renderProgram->log();
		if(!ok) return;

		const auto frag =
			StelOpenGL::globalShaderPrefix(StelOpenGL::FRAGMENT_SHADER) +
			prj->getUnProjectShader() +
			R"(
VARYING highp vec3 ndcPos;
uniform sampler2D mapTex;
uniform mat4 projectionMatrixInverse;
uniform float mapTexTop;
uniform float mapTexBottom;
uniform vec4 bottomCapColor;
uniform vec4 brightness;
uniform vec2 startupLift;
void main(void)
{
	const float PI = 3.14159265;
	vec4 winPos = projectionMatrixInverse * vec4(ndcPos, 1);
	bool unprojectSuccess = false;
	vec3 modelPos = unProject(winPos.x, winPos.y, unprojectSuccess).xyz;
	// First we must compute the derivatives of texture coordinates, and only
	// then decide whether we want to display the !unprojectSuccess case.
	modelPos = normalize(modelPos);
	float modelZenithAngle = acos(modelPos.z);
	float modelLongitude = atan(modelPos.x, modelPos.y);
	float sphElev = 0.5 * PI - modelZenithAngle;
	float sphFoldCos = 0.0;
	float sphFoldEdge = 0.0;
	bool sphOrigamiClipped = false;
	if(startupLift.x < 1.5 && sphElev > 0.0)
	{
		float azNorm = fract(modelLongitude / (2.0 * PI));
		float secF = azNorm * 16.0;
		float secIdx = floor(secF);
		float secFrac = fract(secF);
		float waveOrder = mod(secIdx * 5.0 + 3.0, 16.0) / 16.0;
		float jitter = fract(sin(secIdx * 127.1 + 17.3) * 43758.5453);
		float delay = waveOrder * 0.34 + jitter * 0.18;
		float u = clamp((startupLift.x - delay) / 0.48, 0.0, 1.0);
		float theta = 0.0;
		if(u >= 1.0)
		{
			theta = 1.5707963;
		}
		else if(u > 0.0)
		{
			float rise = 1.0 - pow(1.0 - min(u / 0.54, 1.0), 3.0);
			float post = max(0.0, (u - 0.42) / 0.58);
			float wobble = sin(post * 12.5) * exp(-post * 4.0) * 0.21 * smoothstep(0.32, 0.54, u);
			theta = clamp(rise * 1.5707963 + wobble, 0.0, 1.80);
		}
		float sinT = sin(theta);
		sphFoldCos = max(0.0, cos(theta));
		float foldActive = sin(clamp(theta, 0.0, 1.5707963) * 2.0);
		if(sinT <= 0.015)
		{
			modelZenithAngle = -1.0;
			sphOrigamiClipped = true;
		}
		else
		{
			float effElev = atan(tan(sphElev) / sinT);
			float heightRatio = clamp(effElev / 0.24, 0.0, 1.0);
			float localCentered = secFrac - 0.5;
			float trapezoidScale = 1.0 / max(0.76, 1.0 - 0.22 * sphFoldCos * heightRatio);
			float warpedLocal = localCentered * trapezoidScale;
			if(abs(warpedLocal) > 0.505)
			{
				sphOrigamiClipped = true;
			}
			else
			{
				modelLongitude += (warpedLocal - localCentered) * (2.0 * PI / 16.0);
				modelZenithAngle = 0.5 * PI - effElev;
				sphFoldEdge = smoothstep(0.045, 0.0, 0.5 - abs(warpedLocal)) * foldActive;
			}
		}
	}

	vec2 texc = vec2(modelLongitude/(2.*PI),
					 1.-(modelZenithAngle-mapTexTop)/(mapTexBottom-mapTexTop));

#ifdef textureGrad_SUPPORTED
	// The usual automatic computation of derivatives of texture coordinates
	// breaks down at the discontinuity of atan, resulting in choosing the most
	// minified mip level instead of the correct one, which looks as a seam on
	// the screen. Thus, we need to compute them in a custom way, treating atan
	// as a (continuous) multivalued function. We differentiate
	// atan(modelPosX(x,y), modelPosY(x,y)) with respect to x and y and yield
	// gradLongitude vector.
	vec2 gradModelPosX = vec2(dFdx(modelPos.x), dFdy(modelPos.x));
	vec2 gradModelPosY = vec2(dFdx(modelPos.y), dFdy(modelPos.y));
	vec2 gradLongitude = vec2(modelPos.y*gradModelPosX.s-modelPos.x*gradModelPosY.s,
							  modelPos.y*gradModelPosX.t-modelPos.x*gradModelPosY.t)
														/
											 dot(modelPos, modelPos);
	float texTdx = dFdx(texc.t);
	float texTdy = dFdy(texc.t);
	vec2 texDx = vec2(gradLongitude.s/(2.*PI), texTdx);
	vec2 texDy = vec2(gradLongitude.t/(2.*PI), texTdy);
	vec4 color = textureGrad(mapTex, texc, texDx, texDy);
#else
	vec4 color = texture2D(mapTex, texc);
#endif

	// These "early" returns must be done *after* dFdx/dFdy are computed above
	if(!unprojectSuccess)
	{
		FRAG_COLOR = vec4(0);
		return;
	}
	if(modelZenithAngle > mapTexBottom)
	{
		vec4 cap = bottomCapColor;
		if(startupLift.x < 1.5)
			cap.rgb = mix(vec3(0.012, 0.018, 0.032), cap.rgb, startupLift.y);
		FRAG_COLOR = cap;
		return;
	}
	if(modelZenithAngle < mapTexTop || sphOrigamiClipped)
	{
		FRAG_COLOR = vec4(0);
		return;
	}

	vec4 sphFinal = color * brightness;
	if(startupLift.x < 1.5)
	{
		float rawE = max(0.0, sphElev);
		float elevRim = smoothstep(0.0, 0.16, rawE);
		float foldSheen = pow(sphFoldCos, 1.10) * 0.34;
		float hingeGlint = exp(-rawE * 95.0) * sphFoldCos * 0.38;
		vec3 silRgb = mix(vec3(0.010, 0.015, 0.028), vec3(0.030, 0.048, 0.082), elevRim)
			+ (foldSheen + hingeGlint + sphFoldEdge * 0.24) * vec3(0.28, 0.44, 0.68);
		sphFinal.rgb = mix(silRgb, sphFinal.rgb, startupLift.y);
	}
	FRAG_COLOR = sphFinal;
}
)";
		ok = renderProgram->addShaderFromSourceCode(QOpenGLShader::Fragment, frag);
		if(!renderProgram->log().isEmpty())
			qWarning().noquote() << "LandscapeSpherical: Warnings while compiling fragment shader:\n"
					     << renderProgram->log();

		if(!ok) return;

		renderProgram->bindAttributeLocation("vertex", SKY_VERTEX_ATTRIB_INDEX);

		if(!StelPainter::linkProg(renderProgram.get(), "Spherical landscape render program"))
			return;

		renderProgram->bind();
		shaderVars.mapTex           = renderProgram->uniformLocation("mapTex");
		shaderVars.mapTexTop        = renderProgram->uniformLocation("mapTexTop");
		shaderVars.brightness       = renderProgram->uniformLocation("brightness");
		shaderVars.mapTexBottom     = renderProgram->uniformLocation("mapTexBottom");
		shaderVars.bottomCapColor   = renderProgram->uniformLocation("bottomCapColor");
		shaderVars.projectionMatrixInverse = renderProgram->uniformLocation("projectionMatrixInverse");
		shaderVars.startupLift      = renderProgram->uniformLocation("startupLift");
		renderProgram->release();
	}
	if(!renderProgram || !renderProgram->isLinked())
		return;

	if (!onlyPolygon || !horizonPolygon) // Make sure to draw the regular pano when there is no polygon
	{
		auto& gl = *QOpenGLContext::currentContext()->functions();
		renderProgram->bind();
		const float visibility = static_cast<float>(1.0 - landscapeTransparency);
		const float brightness=core->getFlagClearSky() ? landscapeBrightness : 0.0f;
		renderProgram->setUniformValue(shaderVars.bottomCapColor,
		                               colorToShader(brightness*bottomCapColor[0]),
		                               colorToShader(brightness*bottomCapColor[1]),
		                               colorToShader(brightness*bottomCapColor[2]),
		                               bottomCapColor[0] < 0 ? 0.f : visibility*landFader.getInterstate());

                renderProgram->setUniformValue(shaderVars.brightness,
                                               colorToShader(brightness*landscapeTint[0]),
                                               colorToShader(brightness*landscapeTint[1]),
                                               colorToShader(brightness*landscapeTint[2]),
                                               visibility*landFader.getInterstate());
		const int mainTexSampler = 0;
		mapTex->bind(mainTexSampler);
		renderProgram->setUniformValue(shaderVars.mapTex, mainTexSampler);
		renderProgram->setUniformValue(shaderVars.mapTexTop, mapTexTop);
		renderProgram->setUniformValue(shaderVars.mapTexBottom, mapTexBottom);

		renderProgram->setUniformValue(shaderVars.projectionMatrixInverse,
					       prj->getProjectionMatrix().toQMatrix().inverted());
		renderProgram->setUniformValue(shaderVars.startupLift, OhosStartupChoreography::landscapeLift(), OhosStartupChoreography::landscapeIllum());
		prj->setUnProjectUniforms(*renderProgram);

		gl.glEnable(GL_BLEND);
		gl.glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
		bindVAO();

		gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

		// Since 0.13: Fog also for sphericals...
		if ((mapTexFog) && (core->getSkyDrawer()->getFlagHasAtmosphere()) && core->getFlagClearSky())
		{
			gl.glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_COLOR);
			const float brightness =
				colorToShader(landFader.getInterstate()*fogFader.getInterstate()*(0.1f+0.1f*landscapeBrightness)*visibility);

			renderProgram->setUniformValue(shaderVars.bottomCapColor, 0.f, 0.f, 0.f, 0.f);
			renderProgram->setUniformValue(shaderVars.brightness,
						       brightness, brightness, brightness,
						       visibility*landFader.getInterstate());
			mapTexFog->bind();
			renderProgram->setUniformValue(shaderVars.mapTexTop, fogTexTop);
			renderProgram->setUniformValue(shaderVars.mapTexBottom, fogTexBottom);
			gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
		}

		// Self-luminous layer (Light pollution etc). This looks striking!
		if (mapTexIllum && (lightScapeBrightness>0.0f) && (illumFader.getInterstate()>0.0f) && core->getFlagClearSky())
		{
			gl.glBlendFunc(GL_SRC_ALPHA, GL_ONE);
			const float brightness = colorToShader(lightScapeBrightness*illumFader.getInterstate()*visibility);
			renderProgram->setUniformValue(shaderVars.bottomCapColor, 0.f, 0.f, 0.f, 0.f);
			renderProgram->setUniformValue(shaderVars.brightness,
						       brightness, brightness, brightness,
						       visibility*landFader.getInterstate());
			mapTexIllum->bind();
			renderProgram->setUniformValue(shaderVars.mapTexTop, illumTexTop);
			renderProgram->setUniformValue(shaderVars.mapTexBottom, illumTexBottom);
			gl.glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
		}

		releaseVAO();
		gl.glDisable(GL_BLEND);
		renderProgram->release();
	}

	StelPainter sPainter(prj);
	drawHorizonLine(core, sPainter);
	drawLabels(core, &sPainter);
}

//! Sample landscape texture for transparency. May be used for advanced
//! visibility computation like sunrise on the visible horizon etc.
//! @param azalt: normalized direction in alt-az frame
//! @retval alpha (0..1), where 0=fully transparent.
float LandscapeSpherical::getOpacity(Vec3d azalt) const
{
	if(!validLandscape || (!horizonPolygon && (!mapImage || mapImage->isNull())))
		return (azalt[2]>0.0 ? 0.0f : 1.0f); // can happen if image is misconfigured and failed to load.

	if (angleRotateZOffset!=0.0f)
		azalt.transfo4d(Mat4d::zrotation(static_cast<double>(angleRotateZOffset)));

	// in case we also have a horizon polygon defined, this is trivial and fast.
	if (horizonPolygon)
	{
		if (horizonPolygon->contains(azalt)) return 1.0f; else return 0.0f;
	}
	// Else, sample the image...
	float az, alt_rad;
	StelUtils::rectToSphe(&az, &alt_rad, azalt);

	// QImage has pixel 0/0 in top left corner. We must first find image Y for optionally cropped images.
	// It is possible that sample position is outside cropped texture. in this case, assume full transparency and exit early.

	const float alt_pm1 = 2.0f * alt_rad / M_PIf;               // sampled altitude, -1...+1 linear in altitude angle
	const float img_top_pm1 = 1.0f-2.0f*(mapTexTop    / M_PIf); // the top    line in -1..+1
	if (alt_pm1>img_top_pm1) return 0.0f;
	const float img_bot_pm1 = 1.0f-2.0f*(mapTexBottom / M_PIf); // the bottom line in -1..+1
	if (alt_pm1<img_bot_pm1) return 1.0f; // rare case of a hole in the ground. Even though there is a visible hole, play opaque.

	float y_img_1=(alt_pm1-img_bot_pm1)/(img_top_pm1-img_bot_pm1); // the sampled altitude in 0..1 image height from bottom
	Q_ASSERT(y_img_1<=1.f);
	Q_ASSERT(y_img_1>=0.f);

	int y=static_cast<int>((1.0f-y_img_1)*mapImage->height());           // pixel Y from top.

	az = (M_PIf-az) / M_PIf;                            //  0..2 = N.E.S.W.N

	const float xShift=static_cast<float>(angleRotateZ) /M_PIf; // shift value in -2..2
	float az_phot=az - 0.5f - xShift;      // The 0.5 is caused by regular pano left edge being East. The xShift compensates any configured angleRotateZ
	az_phot=fmodf(az_phot, 2.0f);
	if (az_phot<0) az_phot+=2.0f;                                //  0..2 = image-X

	int x=static_cast<int>((az_phot*0.5f) * mapImage->width()); // pixel X from left.

	QRgb pixVal=mapImage->pixel(x, y);
/*
#ifndef NDEBUG
	// GZ: please leave the comment available for further development!
	qDebug() << "Landscape sampling: az=" << az*180.0 << "° alt=" << alt_pm1*90.0f
			 << "°, xShift[-2..+2]=" << xShift << " az_phot[0..2]=" << az_phot
			 << ", w=" << mapImage->width() << " h=" << mapImage->height()
			 << " --> x:" << x << " y:" << y << " alpha:" << qAlpha(pixVal)/255.0f;
#endif
*/
	return qAlpha(pixVal)/255.0f;
}

Vec3f Landscape::horizonPolygonLineColor(1,0,0);
int Landscape::horizonPolygonLineThickness=1;
int Landscape::labelAngle=45;             // text tilt angle
int Landscape::fontSize=12;               // Used for landscape labels (optionally indicating landscape features)
Vec3f Landscape::labelColor(0,1,0);       // Color for the landscape labels.
double Landscape::landscapeTransparency=0.0;
LinearFader Landscape::illumFader;//! Used to slowly fade in/out illumination painting.
LinearFader Landscape::labelFader;//! Used to slowly fade in/out landscape feature labels.
