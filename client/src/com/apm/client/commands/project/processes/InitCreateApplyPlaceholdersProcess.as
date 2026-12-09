/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		7/12/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.data.project.CreateProjectData;
	import com.apm.data.project.ProjectDefinition;
	import com.apm.utils.FileUtils;

	import flash.filesystem.File;
	import flash.filesystem.FileMode;
	import flash.filesystem.FileStream;
	import flash.utils.ByteArray;


	/**
	 * Substitutes {{placeholder}} tokens across staged template text files, filenames,
	 * and directory names (including multi-segment paths such as {{packagePath}}).
	 *
	 * - Skips binary files (detected via null byte check).
	 * - Leaves unknown {{...}} tokens and GitHub Actions ${{...}} expressions untouched.
	 * - Prevents path traversal outside the staged template root when renaming paths.
	 */
	public class InitCreateApplyPlaceholdersProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateApplyPlaceholdersProcess";

		private static const PLACEHOLDER_PATTERN:RegExp = /(\$)?\{\{\s*([A-Za-z0-9_.-]+)\s*\}\}/g;
		private static const BINARY_CHECK_BYTES:int = 8192;


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _data:CreateProjectData;
		private var _stagedProjectFilePath:String;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function InitCreateApplyPlaceholdersProcess( data:CreateProjectData )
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

			if (!hasAnyPlaceholders( _data.placeholders ))
			{
				complete();
				return;
			}

			try
			{
				Log.d( TAG, "start(): applying placeholders in " + _data.templateRootDir.nativePath );
				_stagedProjectFilePath = _data.templateRootDir.resolvePath( ProjectDefinition.DEFAULT_FILENAME ).nativePath;
				processDirectory( _data.templateRootDir );
				complete();
			}
			catch (e:Error)
			{
				Log.e( TAG, e );
				_data.cleanup();
				failure( "Failed to apply template placeholders: " + e.message );
			}
		}


		////////////////////////////////////////////////////////
		//  INTERNALS
		//

		private function hasAnyPlaceholders( map:Object ):Boolean
		{
			if (map == null) return false;
			for (var key:String in map)
			{
				return true;
			}
			return false;
		}


		private function processDirectory( dir:File ):void
		{
			var entries:Array = dir.getDirectoryListing();
			var pendingFileMoves:Array = [];
			var pendingDirMoves:Array = [];

			// Pass 1: process all file contents and recurse into subdirectories before any moves/merges
			// so entries moved into an existing sibling directory are never traversed a second time.
			for each (var entry:File in entries)
			{
				if (entry.isDirectory)
				{
					processDirectory( entry );

					var newDirName:String = replacePlaceholders( entry.name );
					if (newDirName != entry.name)
					{
						pendingDirMoves.push( { entry: entry, targetName: newDirName } );
					}
				}
				else
				{
					if (entry.nativePath == _stagedProjectFilePath)
					{
						applyPlaceholdersToProjectFile( entry );
					}
					else if (!isBinaryFile( entry ))
					{
						var originalContent:String = FileUtils.readFileContentAsString( entry );
						var updatedContent:String = replacePlaceholders( originalContent );
						if (updatedContent != originalContent)
						{
							FileUtils.writeStringAsFileContent( entry, updatedContent );
						}
					}

					var newFileName:String = replacePlaceholders( entry.name );
					if (newFileName != entry.name)
					{
						pendingFileMoves.push( { entry: entry, targetName: newFileName } );
					}
				}
			}

			// Pass 2: apply deferred file renames and directory moves/merges
			for each (var fileMove:Object in pendingFileMoves)
			{
				var sourceFile:File = fileMove.entry as File;
				var targetFile:File = resolveTargetPath( dir, String( fileMove.targetName ) );
				if (targetFile.nativePath == dir.nativePath)
				{
					throw new Error( "Placeholder replacement produced an empty filename for '" + sourceFile.name + "'" );
				}
				if (targetFile.nativePath != sourceFile.nativePath)
				{
					if (targetFile.exists)
					{
						throw new Error( "Placeholder expansion caused a file collision: '"
								+ relativeToRoot( targetFile ) + "' already exists" );
					}
					if (!targetFile.parent.exists) targetFile.parent.createDirectory();
					sourceFile.moveTo( targetFile, false );
				}
			}

			for each (var dirMove:Object in pendingDirMoves)
			{
				var sourceDir:File = dirMove.entry as File;
				var targetDir:File = resolveTargetPath( dir, String( dirMove.targetName ) );
				moveDirectoryContentsAndRemove( sourceDir, targetDir );
			}
		}


		private function applyPlaceholdersToProjectFile( projectFile:File ):void
		{
			var originalContent:String = FileUtils.readFileContentAsString( projectFile );
			var parsed:Object = JSON.parse( originalContent );
			var substituted:Object = substituteJsonValue( parsed );
			var project:ProjectDefinition = new ProjectDefinition();
			project.parse( JSON.stringify( substituted ) );
			var updatedContent:String = project.stringify();
			if (updatedContent != originalContent)
			{
				project.save( projectFile );
			}
		}


		private function substituteJsonValue( value:* ):*
		{
			if (value is String)
			{
				return replacePlaceholders( String( value ) );
			}
			if (value is Array)
			{
				var arr:Array = value as Array;
				var updatedArr:Array = [];
				for (var i:int = 0; i < arr.length; i++)
				{
					updatedArr.push( substituteJsonValue( arr[ i ] ) );
				}
				return updatedArr;
			}
			if (value != null && typeof( value ) == "object")
			{
				var updatedObj:Object = {};
				for (var key:String in value)
				{
					var updatedKey:String = replacePlaceholders( key );
					updatedObj[ updatedKey ] = substituteJsonValue( value[ key ] );
				}
				return updatedObj;
			}
			return value;
		}


		private function replacePlaceholders( input:String ):String
		{
			var placeholders:Object = _data.placeholders;
			return input.replace( PLACEHOLDER_PATTERN, function ( match:String, prefix:String, key:String, ...rest ):String
			{
				// Preserve GitHub Actions / shell ${{ ... }} expressions
				if (prefix == "$")
				{
					return match;
				}
				if (placeholders.hasOwnProperty( key ))
				{
					return String( placeholders[ key ] );
				}
				return match;
			} );
		}


		private function resolveTargetPath( parentDir:File, relativeName:String ):File
		{
			var normalized:String = relativeName.replace( /\\/g, "/" );
			var segments:Array = normalized.split( "/" );
			var target:File = parentDir;

			for each (var segment:String in segments)
			{
				if (segment.length == 0 || segment == ".") continue;
				if (segment == "..")
				{
					throw new Error( "Invalid placeholder path segment '..' in '" + relativeName + "'" );
				}
				target = target.resolvePath( segment );
			}

			if (!isWithinRoot( target, _data.templateRootDir ))
			{
				throw new Error( "Resolved placeholder path '" + target.nativePath + "' escapes template root" );
			}

			return target;
		}


		private function moveDirectoryContentsAndRemove( sourceDir:File, targetDir:File ):void
		{
			if (sourceDir.nativePath == targetDir.nativePath) return;

			if (!targetDir.exists)
			{
				if (!targetDir.parent.exists) targetDir.parent.createDirectory();
				sourceDir.moveTo( targetDir, false );
				return;
			}

			if (!targetDir.isDirectory)
			{
				throw new Error( "Placeholder expansion caused a path collision: '"
						+ relativeToRoot( targetDir ) + "' already exists as a file" );
			}

			// Target directory already exists (e.g. overlapping package paths): merge contents
			for each (var child:File in sourceDir.getDirectoryListing())
			{
				var destChild:File = targetDir.resolvePath( child.name );
				if (child.isDirectory)
				{
					moveDirectoryContentsAndRemove( child, destChild );
				}
				else
				{
					if (destChild.exists)
					{
						throw new Error( "Placeholder expansion caused a file collision: '"
								+ relativeToRoot( destChild ) + "' already exists" );
					}
					child.moveTo( destChild, false );
				}
			}
			sourceDir.deleteDirectory( true );
		}


		private function relativeToRoot( path:File ):String
		{
			var rel:String = _data.templateRootDir.getRelativePath( path, true );
			return (rel != null && rel.length > 0) ? rel : path.name;
		}


		private function isBinaryFile( file:File ):Boolean
		{
			var binary:Boolean = false;
			var fs:FileStream = new FileStream();
			try
			{
				fs.open( file, FileMode.READ );
				var bytesToRead:int = Math.min( fs.bytesAvailable, BINARY_CHECK_BYTES );
				if (bytesToRead > 0)
				{
					var bytes:ByteArray = new ByteArray();
					fs.readBytes( bytes, 0, bytesToRead );
					for (var i:int = 0; i < bytes.length; i++)
					{
						if (bytes[ i ] == 0)
						{
							binary = true;
							break;
						}
					}
				}
			}
			finally
			{
				fs.close();
			}
			return binary;
		}


		private static function isWithinRoot( path:File, root:File ):Boolean
		{
			var rootPath:String = root.nativePath;
			if (rootPath.charAt( rootPath.length - 1 ) != File.separator)
			{
				rootPath += File.separator;
			}
			var targetPath:String = path.nativePath;
			return targetPath == root.nativePath || targetPath.indexOf( rootPath ) == 0;
		}

	}
}
