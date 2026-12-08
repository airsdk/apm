/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		7/12/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.client.APM;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.data.project.CreateProjectData;
	import com.apm.data.project.ProjectDefinition;

	import flash.filesystem.File;
	import flash.filesystem.FileMode;
	import flash.filesystem.FileStream;
	import flash.utils.ByteArray;


	/**
	 * Validates that staged template files will not overwrite existing paths in
	 * the working directory, copies them atomically (with rollback on error),
	 * and cleans up staging/temporary archive files.
	 */
	public class InitCreateCopyTemplateProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateCopyTemplateProcess";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _data:CreateProjectData;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function InitCreateCopyTemplateProcess( data:CreateProjectData )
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

			var workingDir:File = new File( APM.config.workingDirectory );
			var workingProjectFile:File = workingDir.resolvePath( ProjectDefinition.DEFAULT_FILENAME );
			var conflict:String = findConflict( _data.templateRootDir, workingDir, workingProjectFile );
			if (conflict != null)
			{
				_data.cleanup();
				failure( "Template would overwrite an existing path: " + conflict );
				return;
			}

			var stagedProjectFile:File = _data.templateRootDir.resolvePath( ProjectDefinition.DEFAULT_FILENAME );
			var deferProjectOverwrite:Boolean = _data.overwriteProjectFile
					&& workingProjectFile.exists
					&& !workingProjectFile.isDirectory
					&& stagedProjectFile.exists
					&& !stagedProjectFile.isDirectory;

			var originalProjectBytes:ByteArray = null;
			var overwroteProjectFile:Boolean = false;
			var copiedFiles:Array = [];
			var createdDirectories:Array = [];
			try
			{
				if (deferProjectOverwrite)
				{
					originalProjectBytes = readFileBytes( workingProjectFile );
				}

				copyDirectoryContents(
						_data.templateRootDir,
						workingDir,
						deferProjectOverwrite ? stagedProjectFile : null,
						copiedFiles,
						createdDirectories
				);

				if (deferProjectOverwrite)
				{
					stagedProjectFile.copyTo( workingProjectFile, true );
					overwroteProjectFile = true;
				}

				if (workingProjectFile.exists)
				{
					APM.config.projectDefinition = new ProjectDefinition().load( workingProjectFile );
				}
			}
			catch (e:Error)
			{
				Log.e( TAG, e );
				rollbackCommit( copiedFiles, createdDirectories, workingProjectFile, originalProjectBytes, overwroteProjectFile );
				_data.cleanup();
				failure( "Failed to copy template files: " + e.message );
				return;
			}

			_data.cleanup();

			APM.io.writeResult( true, "Extracted template files from " + _data.sourceDescription );
			complete();
		}


		////////////////////////////////////////////////////////
		//  INTERNALS
		//

		private function findConflict( sourceDir:File, destinationDir:File, workingProjectFile:File ):String
		{
			for each (var source:File in sourceDir.getDirectoryListing())
			{
				var destination:File = destinationDir.resolvePath( source.name );
				if (source.isDirectory)
				{
					if (destination.exists && !destination.isDirectory) return destination.nativePath;
					if (destination.exists)
					{
						var nestedConflict:String = findConflict( source, destination, workingProjectFile );
						if (nestedConflict != null) return nestedConflict;
					}
				}
				else if (destination.exists)
				{
					if (_data.overwriteProjectFile && destination.nativePath == workingProjectFile.nativePath)
					{
						continue;
					}
					return destination.nativePath;
				}
			}
			return null;
		}


		private function copyDirectoryContents(
				sourceDir:File,
				destinationDir:File,
				deferredSourceFile:File,
				copiedFiles:Array,
				createdDirectories:Array ):void
		{
			for each (var source:File in sourceDir.getDirectoryListing())
			{
				if (deferredSourceFile != null && source.nativePath == deferredSourceFile.nativePath)
				{
					continue;
				}
				var destination:File = destinationDir.resolvePath( source.name );
				if (source.isDirectory)
				{
					if (!destination.exists)
					{
						destination.createDirectory();
						createdDirectories.push( destination );
					}
					copyDirectoryContents( source, destination, deferredSourceFile, copiedFiles, createdDirectories );
				}
				else
				{
					source.copyTo( destination, false );
					copiedFiles.push( destination );
				}
			}
		}


		private function rollbackCommit(
				copiedFiles:Array,
				createdDirectories:Array,
				workingProjectFile:File,
				originalProjectBytes:ByteArray,
				overwroteProjectFile:Boolean ):void
		{
			for (var i:int = copiedFiles.length - 1; i >= 0; --i)
			{
				var copiedFile:File = copiedFiles[ i ] as File;
				try
				{
					if (copiedFile.exists) copiedFile.deleteFile();
				}
				catch (e:Error)
				{
					Log.e( TAG, e );
				}
			}
			for (i = createdDirectories.length - 1; i >= 0; --i)
			{
				var createdDirectory:File = createdDirectories[ i ] as File;
				try
				{
					if (createdDirectory.exists) createdDirectory.deleteDirectory();
				}
				catch (directoryError:Error)
				{
					Log.e( TAG, directoryError );
				}
			}
			if (overwroteProjectFile && originalProjectBytes != null && workingProjectFile != null)
			{
				try
				{
					writeFileBytes( workingProjectFile, originalProjectBytes );
				}
				catch (restoreError:Error)
				{
					Log.e( TAG, restoreError );
				}
			}
		}


		private static function readFileBytes( file:File ):ByteArray
		{
			var bytes:ByteArray = new ByteArray();
			var fs:FileStream = new FileStream();
			try
			{
				fs.open( file, FileMode.READ );
				fs.readBytes( bytes );
			}
			finally
			{
				fs.close();
			}
			return bytes;
		}


		private static function writeFileBytes( file:File, bytes:ByteArray ):void
		{
			var fs:FileStream = new FileStream();
			try
			{
				fs.open( file, FileMode.WRITE );
				fs.writeBytes( bytes );
			}
			finally
			{
				fs.close();
			}
		}

	}
}
