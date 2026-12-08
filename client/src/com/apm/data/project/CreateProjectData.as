/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		7/12/2026
 */
package com.apm.data.project
{
	import com.apm.data.packages.PackageDefinitionFile;
	import com.apm.data.packages.PackageDependency;
	import com.apm.data.packages.PackageVersion;
	import com.apm.remote.repository.RepositoryQueryOptions;
	import com.apm.utils.FileUtils;

	import flash.filesystem.File;


	/**
	 * Shared state object passed across the modular project-creation ProcessQueue stages.
	 */
	public class CreateProjectData
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		public static const SOURCE_REPOSITORY:String = "repository";
		public static const SOURCE_LOCAL:String = "local";
		public static const SOURCE_GITHUB:String = "github";

		private static const GITHUB_PREFIX:String = "github:";
		private static const GITHUB_URL_PATTERN:RegExp = /^https?:\/\/github\.com\/([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+?)(?:\.git)?(?:\/(?:tree\/([^#\s]+?)|releases\/tag\/([^#\s]+?)|releases\/(latest)))?(?:#([^\s]+))?\/?$/;
		private static const GITHUB_SHORT_PATTERN:RegExp = /^github:([A-Za-z0-9_.-]+)\/([A-Za-z0-9_.-]+?)(?:\.git)?(?:#([^\s]+))?\/?$/;


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		public var sourceType:String;
		public var sourceDescription:String = "";

		// Repository source
		public var packageIdentifier:String = null;
		public var version:String = "latest";
		public var queryOptions:RepositoryQueryOptions = null;
		public var packageVersion:PackageVersion = null;

		// GitHub source
		public var githubOwner:String = null;
		public var githubRepo:String = null;
		public var githubRef:String = null;

		// Shared pipeline state
		public var archiveFile:File = null;
		public var deleteArchiveOnCleanup:Boolean = false;
		public var packageDefinitionFile:PackageDefinitionFile = null;
		public var stagingDir:File = null;
		public var templateRootDir:File = null;
		public var stripTopLevelDir:Boolean = false;
		public var requireSrcDirectory:Boolean = false;
		public var excludedRootEntries:Array = [];
		public var templateProvidedProjectFile:Boolean = false;
		public var overwriteProjectFile:Boolean = false;
		public var placeholders:Object = {};
		public var dependencies:Vector.<PackageDependency> = new Vector.<PackageDependency>();


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function CreateProjectData( sourceType:String )
		{
			this.sourceType = sourceType;
		}


		public static function forRepository(
				packageIdentifier:String,
				version:String,
				queryOptions:RepositoryQueryOptions = null ):CreateProjectData
		{
			var data:CreateProjectData = new CreateProjectData( SOURCE_REPOSITORY );
			data.packageIdentifier = packageIdentifier;
			data.version = version;
			data.queryOptions = queryOptions;
			data.sourceDescription = packageIdentifier;
			data.stripTopLevelDir = false;
			data.requireSrcDirectory = true;
			data.excludedRootEntries = [
				PackageDefinitionFile.DEFAULT_FILENAME,
				"CHANGELOG.md",
				"LICENSE.md",
				ProjectDefinition.DEFAULT_FILENAME,
				ProjectLock.DEFAULT_FILENAME,
				".DS_Store"
			];
			return data;
		}


		public static function forLocalPackage( localPackageFile:File ):CreateProjectData
		{
			var data:CreateProjectData = new CreateProjectData( SOURCE_LOCAL );
			data.archiveFile = localPackageFile;
			data.sourceDescription = localPackageFile.name;
			data.stripTopLevelDir = false;
			data.requireSrcDirectory = true;
			data.excludedRootEntries = [
				PackageDefinitionFile.DEFAULT_FILENAME,
				"CHANGELOG.md",
				"LICENSE.md",
				ProjectDefinition.DEFAULT_FILENAME,
				ProjectLock.DEFAULT_FILENAME,
				".DS_Store"
			];
			return data;
		}


		public static function isGitHubSource( input:String ):Boolean
		{
			if (input == null) return false;
			return input.indexOf( GITHUB_PREFIX ) == 0 || GITHUB_URL_PATTERN.test( input );
		}


		public static function forGitHub( input:String, explicitRef:String = null ):CreateProjectData
		{
			if (input == null) return null;

			var owner:String = null;
			var repo:String = null;
			var ref:String = null;
			var match:Array;

			if (input.indexOf( GITHUB_PREFIX ) == 0)
			{
				match = GITHUB_SHORT_PATTERN.exec( input );
				if (match == null) return null;
				owner = match[ 1 ];
				repo = match[ 2 ];
				ref = match[ 3 ];
			}
			else
			{
				match = GITHUB_URL_PATTERN.exec( input );
				if (match == null) return null;
				owner = match[ 1 ];
				repo = match[ 2 ];
				ref = match[ 6 ] || match[ 4 ] || match[ 3 ] || match[ 5 ] || null;
			}

			if (!isValidGitHubSegment( owner ) || !isValidGitHubSegment( repo ))
			{
				return null;
			}

			if (explicitRef != null && explicitRef.length > 0)
			{
				ref = explicitRef;
			}

			var data:CreateProjectData = new CreateProjectData( SOURCE_GITHUB );
			data.githubOwner = owner;
			data.githubRepo = repo;
			data.githubRef = (ref != null && ref.length > 0) ? ref : null;
			data.sourceDescription = "github:" + owner + "/" + repo + (data.githubRef != null ? "#" + data.githubRef : "");
			data.deleteArchiveOnCleanup = true;
			data.stripTopLevelDir = true;
			data.requireSrcDirectory = false;
			data.excludedRootEntries = [
				".git",
				"apm_packages",
				ProjectLock.DEFAULT_FILENAME,
				".DS_Store"
			];
			return data;
		}


		private static function isValidGitHubSegment( segment:String ):Boolean
		{
			return segment != null
					&& segment.length > 0
					&& segment != "."
					&& segment != "..";
		}


		public function populateProjectPlaceholders( project:ProjectDefinition ):void
		{
			if (project == null) return;

			var appId:String = (project.applicationId != null) ? project.applicationId : "";
			var appName:String = (project.applicationName is String) ? String( project.applicationName ) : "";
			var appFilename:String = (project.applicationFilename != null) ? project.applicationFilename : "";
			var appVersion:String = (project.version != null) ? project.version : "";

			placeholders[ "applicationId" ] = appId;
			placeholders[ "applicationName" ] = appName;
			placeholders[ "applicationFilename" ] = appFilename;
			placeholders[ "version" ] = appVersion;
			placeholders[ "packagePath" ] = appId.replace( /\./g, "/" );
		}


		public function cleanup():void
		{
			if (stagingDir != null && stagingDir.exists)
			{
				try
				{
					stagingDir.deleteDirectory( true );
				}
				catch (e:Error)
				{
				}
			}
			stagingDir = null;
			templateRootDir = null;

			if (deleteArchiveOnCleanup && archiveFile != null && archiveFile.exists)
			{
				try
				{
					archiveFile.deleteFile();
				}
				catch (e:Error)
				{
				}
				archiveFile = null;
			}
		}


		public function createStagingDirectory():File
		{
			var tempRoot:File = FileUtils.tmpDirectory;
			if (!tempRoot.exists) tempRoot.createDirectory();

			var stage:File = tempRoot.resolvePath(
					"init-create-" + new Date().time + "-" + int( Math.random() * 1000000 )
			);
			stage.createDirectory();
			stagingDir = stage;
			return stage;
		}

	}
}
