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
	import flash.filesystem.FileMode;
	import flash.filesystem.FileStream;
	import flash.utils.ByteArray;
	import flash.utils.Endian;

	import org.as3commons.zip.IZipFile;
	import org.as3commons.zip.Zip;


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

		private static const ZIP_EOCD_SIGNATURE:uint = 0x06054b50;
		private static const ZIP_CD_SIGNATURE:uint = 0x02014b50;
		private static const UNIX_FILE_TYPE_MASK:uint = 0xF000;
		private static const UNIX_SYMLINK_MODE:uint = 0xA000;
		private static const WINDOWS_DRIVE_PATTERN:RegExp = /^[A-Za-z]:/;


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

			var archiveError:String = validateArchiveEntries( _data.archiveFile );
			if (archiveError != null)
			{
				_data.cleanup();
				failure( archiveError );
				return;
			}

			var stagingDir:File = _data.createStagingDirectory();
			Log.d( TAG, "start(): extracting " + _data.archiveFile.nativePath + " -> " + stagingDir.nativePath );

			var extractQueue:ProcessQueue = new ProcessQueue();
			extractQueue.addProcess( new ExtractZipProcess( _data.archiveFile, stagingDir, false ) );

			extractQueue.start(
					function ():void
					{
						var extractedTreeError:String = validateExtractedTree( stagingDir, stagingDir );
						if (extractedTreeError != null)
						{
							_data.cleanup();
							failure( extractedTreeError );
							return;
						}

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

						if (_data.sourceType == CreateProjectData.SOURCE_GITHUB)
						{
							var validationError:String = inspectGitHubTemplatePackageDefinition( rootDir );
							if (validationError != null)
							{
								_data.cleanup();
								failure( validationError );
								return;
							}
						}

						var stagedProjectFile:File = rootDir.resolvePath( ProjectDefinition.DEFAULT_FILENAME );
						_data.templateProvidedProjectFile = stagedProjectFile.exists && !stagedProjectFile.isDirectory;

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

		/**
		 * Validates all entries in a ZIP archive before extraction to prevent
		 * zip-slip path traversal, absolute paths, and symbolic link entries.
		 */
		private function validateArchiveEntries( archiveFile:File ):String
		{
			var sourceBytes:ByteArray = new ByteArray();
			var fs:FileStream = new FileStream();
			try
			{
				fs.open( archiveFile, FileMode.READ );
				fs.readBytes( sourceBytes );
			}
			catch (readErr:Error)
			{
				Log.e( TAG, readErr );
				return "Failed to read template archive: " + readErr.message;
			}
			finally
			{
				fs.close();
			}

			// 1. Inspect central directory headers for Unix symlinks and unsafe entry names
			var cdError:String = validateZipCentralDirectory( sourceBytes );
			if (cdError != null)
			{
				return cdError;
			}

			// 2. Also validate every entry parsed by as3commons Zip (used by the AS3 fallback)
			try
			{
				sourceBytes.position = 0;
				var zip:Zip = new Zip();
				zip.loadBytes( sourceBytes );
				for (var i:uint = 0; i < zip.getFileCount(); i++)
				{
					var zipFile:IZipFile = zip.getFileAt( i );
					var entryError:String = validateArchiveEntryPath( zipFile.filename );
					if (entryError != null)
					{
						return entryError;
					}
				}
			}
			catch (zipErr:Error)
			{
				Log.e( TAG, zipErr );
				return "Invalid template archive: " + zipErr.message;
			}

			return null;
		}


		private function validateZipCentralDirectory( bytes:ByteArray ):String
		{
			if (bytes.length < 22)
			{
				return "Invalid template archive: file is too small to be a valid zip";
			}

			bytes.endian = Endian.LITTLE_ENDIAN;

			var minOffset:int = Math.max( 0, bytes.length - 65557 );
			var eocdOffset:int = -1;
			for (var pos:int = bytes.length - 22; pos >= minOffset; --pos)
			{
				bytes.position = pos;
				if (bytes.readUnsignedInt() == ZIP_EOCD_SIGNATURE)
				{
					bytes.position = pos + 20;
					var zipCommentLen:uint = bytes.readUnsignedShort();
					if (pos + 22 + zipCommentLen == bytes.length)
					{
						eocdOffset = pos;
						break;
					}
				}
			}

			if (eocdOffset < 0)
			{
				return "Invalid template archive: missing zip central directory";
			}

			bytes.position = eocdOffset + 10;
			var totalEntries:uint = bytes.readUnsignedShort();
			var cdSize:uint = bytes.readUnsignedInt();
			var cdOffset:uint = bytes.readUnsignedInt();

			if (cdOffset + cdSize > bytes.length)
			{
				return "Invalid template archive: corrupt zip central directory";
			}

			var cursor:uint = cdOffset;
			for (var i:uint = 0; i < totalEntries; i++)
			{
				if (cursor + 46 > bytes.length)
				{
					return "Invalid template archive: truncated central directory entry";
				}

				bytes.position = cursor;
				if (bytes.readUnsignedInt() != ZIP_CD_SIGNATURE)
				{
					return "Invalid template archive: invalid central directory signature";
				}

				var versionMadeBy:uint = bytes.readUnsignedShort();
				var hostOS:uint = versionMadeBy >>> 8;

				bytes.position = cursor + 28;
				var filenameLen:uint = bytes.readUnsignedShort();
				var extraLen:uint = bytes.readUnsignedShort();
				var commentLen:uint = bytes.readUnsignedShort();

				bytes.position = cursor + 38;
				var externalAttrs:uint = bytes.readUnsignedInt();

				if (cursor + 46 + filenameLen + extraLen + commentLen > bytes.length)
				{
					return "Invalid template archive: truncated central directory entry";
				}

				bytes.position = cursor + 46;
				var filename:String = bytes.readUTFBytes( filenameLen );

				var pathError:String = validateArchiveEntryPath( filename );
				if (pathError != null)
				{
					return pathError;
				}

				// Reject Unix/macOS symbolic link entries (S_IFLNK = 0120000 / 0xA000)
				if (hostOS == 3 || hostOS == 19)
				{
					var unixMode:uint = externalAttrs >>> 16;
					if ((unixMode & UNIX_FILE_TYPE_MASK) == UNIX_SYMLINK_MODE)
					{
						return "Unsafe template archive entry (symbolic link not permitted): " + filename;
					}
				}

				cursor += 46 + filenameLen + extraLen + commentLen;
			}

			return null;
		}


		private static function validateArchiveEntryPath( entryPath:String ):String
		{
			if (entryPath == null || entryPath.length == 0)
			{
				return "Invalid template archive: empty entry path";
			}
			if (entryPath.indexOf( "\x00" ) >= 0)
			{
				return "Unsafe template archive entry (null byte): " + entryPath;
			}

			var normalized:String = entryPath.replace( /\\/g, "/" );
			if (normalized.charAt( 0 ) == "/" || WINDOWS_DRIVE_PATTERN.test( normalized ))
			{
				return "Unsafe template archive entry (absolute path not permitted): " + entryPath;
			}

			var segments:Array = normalized.split( "/" );
			for each (var segment:String in segments)
			{
				if (segment == "..")
				{
					return "Unsafe template archive entry (path traversal not permitted): " + entryPath;
				}
			}

			return null;
		}


		/**
		 * Defense-in-depth post-extraction check ensuring no symbolic links or
		 * paths escaping stagingDir exist before any template processing runs.
		 */
		private function validateExtractedTree( dir:File, stagingRoot:File ):String
		{
			var canonicalRoot:File = new File( stagingRoot.nativePath );
			canonicalRoot.canonicalize();
			var rootPrefix:String = canonicalRoot.nativePath;
			if (rootPrefix.charAt( rootPrefix.length - 1 ) != File.separator)
			{
				rootPrefix += File.separator;
			}

			return checkDirectoryForUnsafeLinks( dir, canonicalRoot.nativePath, rootPrefix );
		}


		private function checkDirectoryForUnsafeLinks( dir:File, canonicalRootPath:String, rootPrefix:String ):String
		{
			for each (var entry:File in dir.getDirectoryListing())
			{
				if (entry.isSymbolicLink)
				{
					return "Unsafe template archive entry (symbolic link not permitted): " + entry.name;
				}

				var resolved:File = new File( entry.nativePath );
				resolved.canonicalize();
				if (resolved.nativePath != canonicalRootPath && resolved.nativePath.indexOf( rootPrefix ) != 0)
				{
					return "Unsafe template archive entry escapes staging directory: " + entry.name;
				}

				if (entry.isDirectory)
				{
					var nestedError:String = checkDirectoryForUnsafeLinks( entry, canonicalRootPath, rootPrefix );
					if (nestedError != null) return nestedError;
				}
			}
			return null;
		}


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

				// Strip APM package metadata, any template project.apm (package.json is authoritative),
				// and any committed .airpackage archives from the repo root
				var metadataFiles:Array = [
					PackageDefinitionFile.DEFAULT_FILENAME,
					ProjectDefinition.DEFAULT_FILENAME,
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
