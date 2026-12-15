/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		23/8/2021
 */
package com.apm.client.commands.project.processes
{
	import com.apm.client.APM;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.data.packages.PackageDefinition;
	import com.apm.data.packages.PackageDefinitionFile;
	import com.apm.data.packages.PackageIdentifier;
	import com.apm.data.project.ApplicationDescriptor;
	import com.apm.utils.FileUtils;
	import com.apm.utils.ProjectPackageCache;

	import flash.filesystem.File;
	import flash.filesystem.FileMode;
	import flash.filesystem.FileStream;

	public class ApplicationDescriptorGenerationProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "ApplicationDescriptorGenerationProcess";

		/**
		 * Prefixes for known dependency extension repositories whose extensions should be
		 * removed from the application descriptor if not present in the installed apm packages.
		 */
		private static const KNOWN_DEPENDENCY_EXTENSION_PREFIXES:Array = [
			// https://github.com/airnativeextensions/ANE-GooglePlayServices
			"com.distriqt.playservices.",
			"com.google.firebase.",

			// https://github.com/airnativeextensions/ANE-GooglePlay
			"com.google.android.play.",

			// https://github.com/airnativeextensions/ANE-AndroidSupport
			"androidx.",
			"com.distriqt.androidx.",
			"com.distriqt.androidsupport.",
			"io.insert.koin.",

			// https://github.com/airnativeextensions/ANE-HuaweiMobileServices
			"com.huawei.hms.",

			// https://github.com/airnativeextensions/ANE-SquareLibs
			"com.distriqt.square."
		];

		/**
		 * Exact identifiers for known dependency extensions (from the repositories above
		 * and ANE-Bolts) that do not share a common prefix.
		 */
		private static const KNOWN_DEPENDENCY_EXTENSION_IDS:Array = [
			// https://github.com/airnativeextensions/ANE-GooglePlayServices
			"com.google.android.play",

			// https://github.com/airnativeextensions/ANE-AndroidSupport
			"com.android.installreferrer",
			"com.bumptech.glide",
			"com.google.android.datatransport",
			"com.google.android.material",
			"com.google.android.recaptcha",
			"com.google.code.gson",
			"com.google.dagger",
			"com.google.guava",
			"com.google.protobuflite",
			"com.jetbrains.kotlin",
			"com.jetbrains.kotlinx",
			"io.grpc",
			"io.reactivex",
			"org.jacoco",
			"org.ow2.asm",

			// https://github.com/airnativeextensions/ANE-Bolts
			"com.distriqt.Bolts"
		];


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _appDescriptor:ApplicationDescriptor;
		private var _outputPath:String;

		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function ApplicationDescriptorGenerationProcess( appDescriptor:ApplicationDescriptor, outputPath:String )
		{
			_appDescriptor = appDescriptor;
			_outputPath = outputPath;
		}


		override public function start( completeCallback:Function = null, failureCallback:Function = null ):void
		{
			super.start( completeCallback, failureCallback );
			try
			{
				APM.io.showSpinner( "Updating app descriptor" );

				//
				//	LOAD TEMPLATE

				var configDescriptorPath:String = "application-descriptor.xml";

				var configDescriptor:File = new File( APM.config.configDirectory ).resolvePath( configDescriptorPath );
				var specifiedDescriptor:File = FileUtils.getSourceForPath( _outputPath );

				if (configDescriptor.exists)
				{
					Log.d( TAG, "Loading " + configDescriptorPath );
					_appDescriptor.load( configDescriptor );
					if (!_appDescriptor.isValid())
					{
						Log.l( TAG, _appDescriptor.validate() );
					}
				}
				else if (specifiedDescriptor.exists)
				{
					Log.d( TAG, "Loading " + _outputPath );
					_appDescriptor.load( specifiedDescriptor );
					if (!_appDescriptor.isValid())
					{
						Log.l( TAG, _appDescriptor.validate() );
					}
				}

				// Check if the loaded descriptor is valid, otherwise use the template
				if (!_appDescriptor.isValid())
				{
					Log.d( TAG, "Loading application descriptor template" );
					_appDescriptor.loadString( ApplicationDescriptor.APPLICATION_DESCRIPTOR_TEMPLATE );
				}

				_appDescriptor.updateFromProjectDefinition( APM.config.projectDefinition, APM.config.buildType );

				if (APM.config.projectLock != null)
				{
					for each (var packageIdentifier:String in APM.config.projectLock.uninstalledPackageIdentifiers)
					{
						_appDescriptor.removeExtension(
								PackageIdentifier.identifierWithoutVariant( packageIdentifier )
						);
					}
				}

				var includedPackages:Vector.<PackageDefinitionFile> = new <PackageDefinitionFile>[];
				var includedExtensionIDs:Object = {};
				for each (var packageDefinition:PackageDefinitionFile in ProjectPackageCache.getPackages())
				{
					if (packageDefinition.packageDef.type == PackageDefinition.TYPE_ANE)
					{
						if (isUninstalledPackage( packageDefinition.packageDef.identifier ))
						{
							Log.d( TAG, "Skipping uninstalled cached package: " + packageDefinition.packageDef.identifier );
							continue;
						}
						if (APM.config.projectDefinition.shouldIncludePackage( packageDefinition.version ))
						{
							includedPackages.push( packageDefinition );
							includedExtensionIDs[ PackageIdentifier.identifierWithoutVariant( packageDefinition.packageDef.identifier ).toLowerCase() ] = true;
						}
					}
				}

				for each (var existingExtensionID:String in _appDescriptor.getExtensions())
				{
					if (!includedExtensionIDs.hasOwnProperty( existingExtensionID.toLowerCase() )
							&& isKnownDependencyExtension( existingExtensionID ))
					{
						Log.d( TAG, "Removing unused dependency extension: " + existingExtensionID );
						_appDescriptor.removeExtension( existingExtensionID );
					}
				}

				for each (var includedPackage:PackageDefinitionFile in includedPackages)
				{
					_appDescriptor.addExtension(
							PackageIdentifier.identifierWithoutVariant( includedPackage.packageDef.identifier ),
							APM.config.projectDefinition.shouldDelayLoadPackage( includedPackage.packageDef.identifier, APM.config.buildType )
					);
				}

				_appDescriptor.save( specifiedDescriptor );

				APM.io.stopSpinner( true, "App descriptor generated: " + specifiedDescriptor.nativePath );
				complete();
			}
			catch (e:Error)
			{
				Log.e( TAG, e );
				APM.io.stopSpinner( false, "Error: " + e.message );
				failure( e.message );
			}
		}


		private static function isUninstalledPackage( packageIdentifier:String ):Boolean
		{
			if (APM.config.projectLock == null || packageIdentifier == null)
			{
				return false;
			}
			for each (var uninstalledId:String in APM.config.projectLock.uninstalledPackageIdentifiers)
			{
				if (PackageIdentifier.isEquivalent( uninstalledId, packageIdentifier ))
				{
					return true;
				}
			}
			return false;
		}


		public static function isKnownDependencyExtension( extensionID:String ):Boolean
		{
			if (extensionID == null || extensionID.length == 0)
			{
				return false;
			}
			var normalized:String = PackageIdentifier.identifierWithoutVariant( extensionID ).toLowerCase();
			for each (var prefix:String in KNOWN_DEPENDENCY_EXTENSION_PREFIXES)
			{
				if (normalized.indexOf( prefix.toLowerCase() ) == 0)
				{
					return true;
				}
			}
			for each (var id:String in KNOWN_DEPENDENCY_EXTENSION_IDS)
			{
				if (normalized == id.toLowerCase())
				{
					return true;
				}
			}
			return false;
		}


		private function writeApplicationTemplate( file:File ):void
		{
			var fs:FileStream = new FileStream();
			fs.open( file, FileMode.WRITE );
			fs.writeUTFBytes( ApplicationDescriptor.APPLICATION_DESCRIPTOR_TEMPLATE.toString() );
			fs.close();
		}


	}

}
