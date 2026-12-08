/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		7/12/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.client.APM;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.data.packages.PackageDependency;
	import com.apm.data.packages.PackageParameter;
	import com.apm.data.project.CreateProjectData;
	import com.apm.data.project.ProjectDefinition;
	import com.apm.data.project.ProjectPackageDependency;

	import flash.filesystem.File;


	/**
	 * Prompts the user for project identity (Application Identifier, Name, Version) and
	 * any custom template parameters, writes project.apm into the staged template directory,
	 * and populates CreateProjectData.placeholders before placeholder substitution and copy.
	 */
	public class InitCreateProjectProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateProjectProcess";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _data:CreateProjectData;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function InitCreateProjectProcess( data:CreateProjectData )
		{
			super();
			_data = data;
		}


		override public function start( completeCallback:Function = null, failureCallback:Function = null ):void
		{
			super.start( completeCallback, failureCallback );

			if (_data.templateRootDir == null || !_data.templateRootDir.exists)
			{
				_data.cleanup();
				failure( "Staged template directory does not exist" );
				return;
			}

			var stagedProjectFile:File = _data.templateRootDir.resolvePath( ProjectDefinition.DEFAULT_FILENAME );

			try
			{
				// Check if working directory already contains a project.apm
				if (APM.config.projectDefinition != null)
				{
					APM.io.writeLine( "Already have a config file " );
					var response:String = APM.io.question( "Overwrite? Y/n", "n" );
					if (response.toLowerCase() != "y")
					{
						// Keep existing project.apm and remove any staged project.apm so CopyTemplate won't conflict
						if (stagedProjectFile.exists && !stagedProjectFile.isDirectory)
						{
							stagedProjectFile.deleteFile();
						}
						_data.templateProvidedProjectFile = false;
						_data.populateProjectPlaceholders( APM.config.projectDefinition );
						promptCustomTemplateParameters();
						complete();
						return;
					}
					_data.overwriteProjectFile = true;
				}

				var project:ProjectDefinition;
				if (_data.templateProvidedProjectFile && stagedProjectFile.exists)
				{
					Log.d( TAG, "Loading template project.apm: " + stagedProjectFile.nativePath );
					project = new ProjectDefinition().load( stagedProjectFile );
					APM.io.writeLine( "Configuring project definition from template" );
				}
				else
				{
					project = new ProjectDefinition();
					APM.io.writeLine( "Creating new project definition file" );
				}

				var defaultId:String = (project.applicationId != null && project.applicationId.length > 0)
						? project.applicationId
						: "com.my.app";
				var defaultName:String = (project.applicationName is String && String( project.applicationName ).length > 0)
						? String( project.applicationName )
						: "My Application";
				var defaultVersion:String = (project.version != null && project.version.length > 0)
						? project.version
						: "1.0.0";

				var appId:String = APM.io.question( "Application Identifier", defaultId );
				var appName:String = APM.io.question( "Application Name", defaultName );
				var appVersion:String = APM.io.question( "Application Version", defaultVersion );

				project.applicationId = appId;
				project.applicationName = appName;
				var sanitizedFilename:String = appName.replace( /[\s\\\/:\*\?"<>\|]/g, "" );
				project.applicationFilename = (sanitizedFilename.length > 0) ? sanitizedFilename : "Main";
				project.version = appVersion;
				if (project.versionLabel == null) project.versionLabel = "";

				project.save( stagedProjectFile );

				_data.populateProjectPlaceholders( project );
				promptCustomTemplateParameters();

				// Collect dependencies declared in a template-supplied project.apm
				if (_data.templateProvidedProjectFile)
				{
					for each (var dep:ProjectPackageDependency in project.dependencies)
					{
						_data.dependencies.push( dep as PackageDependency );
					}
				}

				complete();
			}
			catch (e:Error)
			{
				Log.e( TAG, e );
				_data.cleanup();
				failure( "Failed to initialise project definition: " + e.message );
			}
		}


		////////////////////////////////////////////////////////
		//  INTERNALS
		//

		private function promptCustomTemplateParameters():void
		{
			if (_data.packageDefinitionFile == null || _data.packageDefinitionFile.version == null)
			{
				return;
			}

			var params:Vector.<PackageParameter> = _data.packageDefinitionFile.version.parameters;
			if (params == null || params.length == 0)
			{
				return;
			}

			APM.io.writeLine( "Configuring template parameters" );
			for each (var param:PackageParameter in params)
			{
				if (param.name == null || param.name.length == 0) continue;

				var promptLabel:String = (param.description != null && param.description.length > 0)
						? param.name + " (" + param.description + ")"
						: param.name;
				var defaultVal:String = (param.defaultValue != null) ? param.defaultValue : "";
				var value:String = APM.io.question( promptLabel, defaultVal );
				_data.placeholders[ param.name ] = value;
			}
		}

	}
}
