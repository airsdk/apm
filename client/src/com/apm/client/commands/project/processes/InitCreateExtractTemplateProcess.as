/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		7/12/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.client.processes.ProcessQueue;
	import com.apm.client.processes.generic.ExtractZipProcess;
	import com.apm.data.packages.PackageDefinition;
	import com.apm.data.packages.PackageDefinitionFile;
	import com.apm.data.packages.PackageDependency;
	import com.apm.data.project.CreateProjectData;
	import com.apm.data.project.ProjectDefinition;
	import com.apm.utils.FileUtils;
	import com.apm.utils.PackageFileUtils;

	import flash.filesystem.File;


	/**
	 * Extracts the template archive into a temporary staging directory, unwraps
	 * any GitHub top-level wrapper folder, strips excluded metadata files, and
	 * validates required template structure before anything touches workingDir.
	 */
	public class InitCreateExtractTemplateProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateExtractTemplateProcess";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _data:CreateProjectData;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function InitCreateExtractTemplateProcess( data:CreateProjectData )
		{
			super();
			_data = data;
		}


		override public function start( completeCallback:Function = null, failureCallback:Function = null ):void
		{
			super.start( completeCallback, failureCallback );

			if (_data.archiveFile == null || !_data.archiveFile.exists)
			{
				failure( "Template archive file does not exist" );
				return;
			}

			var stagingDir:File = _data.createStagingDirectory();
			Log.d( TAG, "start(): extracting " + _data.archiveFile.nativePath + " -> " + stagingDir.nativePath );

			var extractQueue:ProcessQueue = new ProcessQueue();
			extractQueue.addProcess( new ExtractZipProcess( _data.archiveFile, stagingDir, false ) );

			extractQueue.start(
					function ():void
					{
						var rootDir:File = _data.stripTopLevelDir
								? resolveUnwrappedRoot( stagingDir )
								: stagingDir;

						if (rootDir == null || !rootDir.exists || !rootDir.isDirectory)
						{
							_data.cleanup();
							failure( "Template archive did not contain any extractable files" );
							return;
						}

						removeExcludedRootEntries( rootDir );

						if (_data.requireSrcDirectory)
						{
							var srcDir:File = rootDir.resolvePath( PackageFileUtils.AIRPACKAGE_SRC_DIR );
							if (!srcDir.exists || !srcDir.isDirectory)
							{
								_data.cleanup();
								failure( "Template package is missing required '" + PackageFileUtils.AIRPACKAGE_SRC_DIR + "' directory" );
								return;
							}
						}

						var stagedProjectFile:File = rootDir.resolvePath( ProjectDefinition.DEFAULT_FILENAME );
						_data.templateProvidedProjectFile = stagedProjectFile.exists && !stagedProjectFile.isDirectory;

						if (_data.sourceType == CreateProjectData.SOURCE_GITHUB && !_data.templateProvidedProjectFile)
						{
							var validationError:String = inspectGitHubTemplatePackageDefinition( rootDir );
							if (validationError != null)
							{
								_data.cleanup();
								failure( validationError );
								return;
							}
						}

						_data.templateRootDir = rootDir;

						complete();
					},
					function ( error:String ):void
					{
						_data.cleanup();
						failure( error );
					}
			);
		}


		////////////////////////////////////////////////////////
		//  INTERNALS
		//

		private function resolveUnwrappedRoot( stagingDir:File ):File
		{
			var entries:Array = [];
			for each (var f:File in stagingDir.getDirectoryListing())
			{
				if (f.name == "__MACOSX" || f.name == ".DS_Store") continue;
				entries.push( f );
			}

			if (entries.length == 1 && (entries[ 0 ] as File).isDirectory)
			{
				return entries[ 0 ] as File;
			}
			return stagingDir;
		}


		private function inspectGitHubTemplatePackageDefinition( rootDir:File ):String
		{
			var stagedPackageJson:File = rootDir.resolvePath( PackageDefinitionFile.DEFAULT_FILENAME );
			if (!stagedPackageJson.exists || stagedPackageJson.isDirectory)
			{
				return null;
			}

			try
			{
				var raw:Object = JSON.parse( FileUtils.readFileContentAsString( stagedPackageJson ) );
				if (raw == null || !raw.hasOwnProperty( "type" ))
				{
					return null;
				}

				var rawType:String = String( raw[ "type" ] );
				if (rawType == PackageDefinition.TYPE_ANE
						|| rawType == PackageDefinition.TYPE_SWC
						|| rawType == PackageDefinition.TYPE_SRC)
				{
					var pkgId:String = raw.hasOwnProperty( "id" ) ? String( raw[ "id" ] ) : _data.sourceDescription;
					return "Package '" + pkgId + "' is of type '" + rawType
							+ "', expected '" + PackageDefinition.TYPE_TEMPLATE + "'";
				}

				if (rawType != PackageDefinition.TYPE_TEMPLATE)
				{
					return null;
				}

				Log.d( TAG, "Detected APM template package.json in GitHub repository" );
				var packageDefFile:PackageDefinitionFile = new PackageDefinitionFile().load( stagedPackageJson );
				_data.packageDefinitionFile = packageDefFile;
				for each (var dep:PackageDependency in packageDefFile.dependencies)
				{
					_data.dependencies.push( dep );
				}

				// Strip APM package metadata and any committed .airpackage archives from the repo root
				var metadataFiles:Array = [
					PackageDefinitionFile.DEFAULT_FILENAME,
					"CHANGELOG.md",
					"LICENSE.md"
				];
				for each (var metaName:String in metadataFiles)
				{
					var metaFile:File = rootDir.resolvePath( metaName );
					if (metaFile.exists && !metaFile.isDirectory)
					{
						metaFile.deleteFile();
					}
				}
				for each (var entry:File in rootDir.getDirectoryListing())
				{
					if (!entry.isDirectory && PackageFileUtils.isAirPackagePath( entry.name ))
					{
						entry.deleteFile();
					}
				}
			}
			catch (e:Error)
			{
				Log.d( TAG, "Ignoring non-APM package.json in GitHub repository: " + e.message );
			}
			return null;
		}


		private function removeExcludedRootEntries( rootDir:File ):void
		{
			for each (var entryName:String in _data.excludedRootEntries)
			{
				var entry:File = rootDir.resolvePath( entryName );
				if (entry.exists)
				{
					if (entry.isDirectory)
					{
						entry.deleteDirectory( true );
					}
					else
					{
						entry.deleteFile();
					}
				}
			}
		}

	}
}
