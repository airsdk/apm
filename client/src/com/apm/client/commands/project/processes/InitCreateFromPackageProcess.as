/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		29/4/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.SemVerRange;
	import com.apm.client.APM;
	import com.apm.client.commands.packages.processes.DownloadPackageProcess;
	import com.apm.client.commands.packages.processes.PackageExtractDefinitionProcess;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.client.processes.ProcessQueue;
	import com.apm.client.processes.generic.ExtractZipProcess;
	import com.apm.client.repositories.PackageResolver;
	import com.apm.data.packages.PackageDefinition;
	import com.apm.data.packages.PackageDefinitionFile;
	import com.apm.data.packages.PackageVersion;
	import com.apm.data.project.ProjectDefinition;
	import com.apm.data.user.PackageCache;
	import com.apm.remote.repository.RepositoryQueryOptions;

	import flash.filesystem.File;


	/**
	 * Orchestrates the full init-create workflow:
	 *
	 * 1. Resolve the named package from the repository (like apm install).
	 * 2. Download the airpackage into the package cache.
	 * 3. Read package.json to discover scripts metadata.
	 * 4. Extract the airpackage contents into the current working directory.
	 * 5. Optionally run lifecycle scripts (init then compile) when allowScripts=true.
	 * 6. Create project.apm in the working directory if not already present.
	 */
	public class InitCreateFromPackageProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateFromPackageProcess";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _packageIdentifier:String;
		private var _version:String;
		private var _allowScripts:Boolean;
		private var _queryOptions:RepositoryQueryOptions;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		/**
		 * @param packageIdentifier   Package id to resolve from the repository (e.g. "helloworld")
		 * @param version             Version string or "latest"
		 * @param allowScripts        When true, lifecycle scripts declared in package.json are executed
		 * @param queryOptions        Optional repository query options (e.g. include-prerelease)
		 */
		public function InitCreateFromPackageProcess(
				packageIdentifier:String,
				version:String,
				allowScripts:Boolean,
				queryOptions:RepositoryQueryOptions = null )
		{
			super();
			_packageIdentifier = packageIdentifier;
			_version = version;
			_allowScripts = allowScripts;
			_queryOptions = queryOptions;
		}


		override public function start( completeCallback:Function = null, failureCallback:Function = null ):void
		{
			super.start( completeCallback, failureCallback );

			Log.d( TAG, "start(): " + _packageIdentifier + "@" + _version );

			APM.io.showSpinner( "Finding package: " + _packageIdentifier );

			PackageResolver.instance.getPackageVersion(
					_packageIdentifier,
					SemVerRange.fromString( _version ),
					null,
					_queryOptions,
					function ( success:Boolean, packageDefinition:PackageDefinition ):void
					{
						var foundVersion:Boolean = success
								&& packageDefinition != null
								&& packageDefinition.versions.length > 0;

						APM.io.stopSpinner(
								foundVersion,
								foundVersion
										? "Found: " + packageDefinition.toString()
										: "No package found: " + _packageIdentifier
						);

						if (!foundVersion)
						{
							failure( "Could not find package: " + _packageIdentifier );
							return;
						}

						resolveDownloadAndExtract( packageDefinition.versions[0] );
					}
			);
		}


		////////////////////////////////////////////////////////
		//  INTERNALS
		//

		private function resolveDownloadAndExtract( packageVersion:PackageVersion ):void
		{
			var cache:PackageCache = new PackageCache( APM.config.airSdkCacheDirectory );
			var cacheFile:File = cache.getPackageFile( packageVersion );
			var workingDir:File = new File( APM.config.workingDirectory );
			var packageDefFile:PackageDefinitionFile = new PackageDefinitionFile();

			// Phase 1: download the airpackage and read its package.json metadata
			var phase1:ProcessQueue = new ProcessQueue();
			phase1.addProcess( new DownloadPackageProcess( packageVersion ) );
			phase1.addProcess( new PackageExtractDefinitionProcess( packageDefFile, cacheFile ) );

			phase1.start(
					function ():void
					{
						// Warn when scripts are declared but --allow-scripts was not supplied
						if (!_allowScripts
								&& packageDefFile.scripts != null
								&& packageDefFile.scripts.hasScripts())
						{
							APM.io.writeLine( "" );
							APM.io.writeLine( "Note: This template declares lifecycle scripts." );
							APM.io.writeLine( "      Re-run with --allow-scripts to execute them:" );
							APM.io.writeLine( "      apm init create " + _packageIdentifier + " --allow-scripts" );
						}

						// Phase 2: extract + optional scripts + project finalisation
						var phase2:ProcessQueue = new ProcessQueue();

						// Always extract the full package into the working directory
						phase2.addProcess( new ExtractZipProcess( cacheFile, workingDir, false ) );

						// Run lifecycle scripts only when explicitly allowed
						if (_allowScripts && packageDefFile.scripts != null)
						{
							if (packageDefFile.scripts.init != null)
							{
								phase2.addProcess( new RunTemplateScriptProcess(
										packageDefFile.scripts.init,
										workingDir,
										workingDir,
										"init"
								) );
							}
							if (packageDefFile.scripts.compile != null)
							{
								phase2.addProcess( new RunTemplateScriptProcess(
										packageDefFile.scripts.compile,
										workingDir,
										workingDir,
										"compile"
								) );
							}
						}

						phase2.addCallback( function ():void
						{
							finalizeProject( workingDir, packageDefFile );
						} );

						phase2.start( complete, failure );
					},
					function ( error:String ):void
					{
						failure( error );
					}
			);
		}


		private function finalizeProject( workingDir:File, packageDefFile:PackageDefinitionFile ):void
		{
			var projectFile:File = workingDir.resolvePath( ProjectDefinition.DEFAULT_FILENAME );

			if (projectFile.exists)
			{
				APM.io.writeResult( true, "Project file already present: " + projectFile.name );
			}
			else
			{
				var project:ProjectDefinition = new ProjectDefinition();
				project.applicationId = packageDefFile.packageDef.identifier;
				project.applicationName = packageDefFile.packageDef.name.length > 0
						? packageDefFile.packageDef.name
						: packageDefFile.packageDef.identifier;
				project.version = "1.0.0";
				project.applicationFilename = project.applicationName.replace( /\s/g, "" );
				project.versionLabel = "";
				project.save( projectFile );
				APM.io.writeResult( true, "Created project file: " + projectFile.name );
			}

			APM.io.writeLine( "" );
			APM.io.writeLine( "Project initialised from template: " + packageDefFile.packageDef.identifier );

			if (packageDefFile.packageDef.type == PackageDefinition.TYPE_BIN)
			{
				APM.io.writeLine( "Template type: bin" );
				APM.io.writeLine( "  src/  - ActionScript source files" );
				APM.io.writeLine( "  bin/  - Compiled bootstrap files" );
				if (!_allowScripts && packageDefFile.scripts != null && packageDefFile.scripts.hasScripts())
				{
					APM.io.writeLine( "" );
					APM.io.writeLine( "Run with --allow-scripts to compile and execute the bootstrap." );
				}
			}
		}

	}
}
