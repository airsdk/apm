/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		29/4/2026
 */
package com.apm.client.commands.project
{
	import com.apm.client.APM;
	import com.apm.client.commands.Command;
	import com.apm.client.commands.project.processes.InitCreateApplyPlaceholdersProcess;
	import com.apm.client.commands.project.processes.InitCreateCopyTemplateProcess;
	import com.apm.client.commands.project.processes.InitCreateDownloadGitHubProcess;
	import com.apm.client.commands.project.processes.InitCreateExtractTemplateProcess;
	import com.apm.client.commands.project.processes.InitCreateInstallDependenciesProcess;
	import com.apm.client.commands.project.processes.InitCreateProjectProcess;
	import com.apm.client.commands.project.processes.InitCreateResolveGitHubRefProcess;
	import com.apm.client.commands.project.processes.InitCreateResolvePackageProcess;
	import com.apm.client.commands.project.processes.InitCreateValidatePackageProcess;
	import com.apm.client.events.CommandEvent;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessQueue;
	import com.apm.client.repositories.PackageResolver;
	import com.apm.data.install.InstallRequest;
	import com.apm.data.project.CreateProjectData;
	import com.apm.remote.repository.RepositoryQueryOptions;
	import com.apm.utils.FileUtils;
	import com.apm.utils.PackageFileUtils;

	import flash.events.EventDispatcher;
	import flash.filesystem.File;


	/**
	 * Implements:
	 *   apm init create &lt;package&gt; [version] [--include-prerelease]
	 *   apm init create &lt;path/local.airpackage&gt;
	 *   apm init create github:&lt;owner&gt;/&lt;repo&gt;[#&lt;ref&gt;]
	 *   apm init create https://github.com/&lt;owner&gt;/&lt;repo&gt;[/tree/&lt;ref&gt;]
	 *
	 * Orchestrates modular processes on a ProcessQueue to resolve/download the template,
	 * extract and copy its files into the working directory, run project initialisation,
	 * and install any declared dependencies.
	 *
	 * The template itself is never added to project.apm or apm_packages.
	 */
	public class InitCreateCommand extends EventDispatcher implements Command
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateCommand";

		public static const NAME:String = "init/create";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _parameters:Array;
		private var _queue:ProcessQueue;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function InitCreateCommand()
		{
			super();
			_parameters = [];
			_queue = new ProcessQueue();
		}


		public function setParameters( parameters:Array ):void
		{
			_parameters = parameters;
		}


		public function get name():String
		{
			return NAME;
		}


		public function get category():String
		{
			return "";
		}


		public function get requiresNetwork():Boolean
		{
			if (_parameters != null && _parameters.length > 0)
			{
				for each (var param:String in _parameters)
				{
					if (param.indexOf( "--" ) == 0) continue;
					return !isLocalAirPackagePath( param );
				}
			}
			return false;
		}


		private static function isHttpUrl( value:String ):Boolean
		{
			return value != null && (value.indexOf( "http://" ) == 0 || value.indexOf( "https://" ) == 0);
		}


		private static function isLocalAirPackagePath( value:String ):Boolean
		{
			return !isHttpUrl( value ) && PackageFileUtils.isAirPackagePath( value );
		}


		public function get requiresProject():Boolean
		{
			return false;
		}


		public function get description():String
		{
			return "initialise a project from a template package or GitHub repository";
		}


		public function get usage():String
		{
			return description + "\n" +
					"\n" +
					"apm init create <package>                  initialise a project from a repository template package\n" +
					"apm init create <package> <version>        initialise from a specific version of a template package\n" +
					"apm init create <path/local.airpackage>    initialise a project from a local airpackage template\n" +
					"apm init create github:<owner>/<repo> [ref] initialise a project from a GitHub repository (optional tag/branch)\n" +
					"apm init create https://github.com/<o>/<r> initialise a project from a GitHub repository or release tag URL\n" +
					"\n" +
					"options:\n" +
					"  --include-prerelease                     include pre-release package versions in the search\n";
		}


		public function execute():void
		{
			Log.d( TAG, "execute(): " + (_parameters.length > 0 ? _parameters[ 0 ] : "...") + "\n" );

			if (_parameters == null || _parameters.length == 0)
			{
				APM.io.writeLine( usage );
				dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
				return;
			}

			try
			{
				var queryOptions:RepositoryQueryOptions = RepositoryQueryOptions.fromParameters( _parameters );
				if (queryOptions == null)
				{
					queryOptions = PackageResolver.instance.getDefaultQueryOptions();
				}

				for each (var param:String in _parameters)
				{
					if (param.indexOf( "--" ) == 0)
					{
						APM.io.writeError( NAME, "Unknown option: " + param );
						APM.io.writeLine( usage );
						dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
						return;
					}
				}

				if (_parameters.length == 0)
				{
					APM.io.writeLine( usage );
					dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
					return;
				}

				var sourceArg:String = _parameters[ 0 ];
				var data:CreateProjectData = null;

				if (isLocalAirPackagePath( sourceArg ))
				{
					// Pathway 1: Local .airpackage template
					var localPackageFile:File = FileUtils.getSourceForPath( sourceArg );
					if (!localPackageFile.exists)
					{
						APM.io.writeError( NAME, "Could not locate local package: " + sourceArg );
						dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
						return;
					}

					data = CreateProjectData.forLocalPackage( localPackageFile );
					_queue.addProcess( new InitCreateValidatePackageProcess( data ) );
				}
				else if (CreateProjectData.isGitHubSource( sourceArg ))
				{
					// Pathway 2: Raw GitHub repository template
					var githubRef:String = (_parameters.length > 1) ? _parameters[ 1 ] : null;
					data = CreateProjectData.forGitHub( sourceArg, githubRef );
					if (data == null)
					{
						APM.io.writeError( NAME, "Invalid GitHub repository reference: " + sourceArg );
						APM.io.writeLine( usage );
						dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
						return;
					}

					_queue.addProcess( new InitCreateResolveGitHubRefProcess( data ) );
					_queue.addProcess( new InitCreateDownloadGitHubProcess( data ) );
				}
				else if (isHttpUrl( sourceArg ))
				{
					APM.io.writeError( NAME, "Unsupported URL '" + sourceArg + "'. Provide a package identifier, local .airpackage path, or GitHub repository URL." );
					APM.io.writeLine( usage );
					dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
					return;
				}
				else
				{
					// Pathway 3: Repository template package
					var version:String = (_parameters.length > 1) ? _parameters[ 1 ] : "latest";

					var request:InstallRequest = new InstallRequest( sourceArg, version, null );
					if (request.semVer == null && request.version != "latest")
					{
						APM.io.writeError( NAME, "Invalid version code: " + request.version );
						dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
						return;
					}

					data = CreateProjectData.forRepository( request.packageIdentifier, request.version, queryOptions );
					_queue.addProcess( new InitCreateResolvePackageProcess( data ) );
					_queue.addProcess( new InitCreateValidatePackageProcess( data ) );
				}

				// Shared downstream stages across all pathways
				_queue.addProcess( new InitCreateExtractTemplateProcess( data ) );
				_queue.addProcess( new InitCreateProjectProcess( data ) );
				_queue.addProcess( new InitCreateApplyPlaceholdersProcess( data ) );
				_queue.addProcess( new InitCreateCopyTemplateProcess( data ) );
				_queue.addProcess( new InitCreateInstallDependenciesProcess( data ) );

				_queue.start(
						function ():void
						{
							APM.io.writeLine( "" );
							APM.io.writeLine( "Project initialised from template: " + data.sourceDescription );
							dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_OK ) );
						},
						function ( error:String ):void
						{
							data.cleanup();
							if (error != null && error.length > 0)
							{
								APM.io.writeError( NAME, error );
							}
							dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
						}
				);
			}
			catch (e:Error)
			{
				APM.io.error( e );
				dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
			}
		}

	}
}
