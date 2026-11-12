/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		29/4/2026
 */
package com.apm.client.commands.project
{
	import com.apm.client.APM;
	import com.apm.client.commands.Command;
	import com.apm.client.commands.packages.processes.InstallQueryPackageProcess;
	import com.apm.client.commands.packages.processes.UninstallPackageProcess;
	import com.apm.client.commands.packages.utils.ProjectDefinitionValidator;
	import com.apm.client.commands.project.processes.InitCreateFromPackageProcess;
	import com.apm.client.events.CommandEvent;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessQueue;
	import com.apm.data.install.InstallData;
	import com.apm.data.install.InstallRequest;
	import com.apm.remote.repository.RepositoryQueryOptions;

	import flash.events.EventDispatcher;


	/**
	 * Implements:  apm init create &lt;package&gt; [version] [--allow-scripts] [--include-prerelease]
	 *
	 * Resolves a named package from the repository, downloads the airpackage, extracts its
	 * contents into the current working directory, and (when --allow-scripts is provided)
	 * runs the lifecycle scripts declared in the package's package.json.
	 *
	 * This command requires no existing project.apm file.
	 */
	public class InitCreateCommand extends EventDispatcher implements Command
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateCommand";

		public static const NAME:String = "init create";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _parameters:Array;
		private var _queue:ProcessQueue;
		private var _installData:InstallData;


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
			return true;
		}


		public function get requiresProject():Boolean
		{
			return false;
		}


		public function get description():String
		{
			return "initialise a project from a repository package template";
		}


		public function get usage():String
		{
			return description + "\n" +
					"\n" +
					"apm init create <package>            resolve and initialise from a repository package template\n" +
					"apm init create <package> <version>  resolve a specific version of the template package\n" +
					"\n" +
					"options:\n" +
					"  --allow-scripts                    execute the template's lifecycle scripts (init and compile)\n" +
					"  --include-prerelease               include pre-release package versions in the search\n";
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
				// Extract flags from parameters, modifying the array in-place
				var allowScripts:Boolean = extractFlag( "--allow-scripts" );
				var queryOptions:RepositoryQueryOptions = RepositoryQueryOptions.fromParameters( _parameters );

				var packageIdentifierOrPath:String = _parameters[ 0 ];
				var version:String = (_parameters.length > 1) ? _parameters[ 1 ] : "latest";

                    //	Install from repository
					var request:InstallRequest = new InstallRequest(
							packageIdentifierOrPath,
							version,
							null,
							null,
							true
					);

					if (request.semVer == null && request.version != "latest")
					{
						// Invalid version passed
						APM.io.writeLine( "Invalid version code : " + request.version );
						dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
						return;
					}

//					switch (ProjectDefinitionValidator.checkPackageAlreadyInstalled( project, request ))
//					{
//						case ProjectDefinitionValidator.NOT_INSTALLED:
//							// not installed
//							break;
//
//						case ProjectDefinitionValidator.ALREADY_INSTALLED:
//							APM.io.writeLine( "Already installed: " + request.packageIdentifier + " >= " + request.version.toString() );
//							dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_OK ) );
//							return;
//
//						case ProjectDefinitionValidator.UNKNOWN_LATEST_REQUESTED:
//							// exists but requesting 'latest'
//							break;
//
//						case ProjectDefinitionValidator.HIGHER_VERSION_REQUESTED:
//							// To upgrade we first uninstall then continue with the install
//							_queue.addProcessToStart( new UninstallPackageProcess( packageIdentifierOrPath,
//																				   packageIdentifierOrPath,
//																				   null,
//																				   null,
//																				   false ) );
//							break;
//					}

					// Install
					_installData.request = request;
					_queue.addProcess(
							new InstallQueryPackageProcess(
									_installData,
									request
							)
					);



//				_queue.addProcess( new InitCreateFromPackageProcess(
//						packageIdentifier,
//						version,
//						allowScripts,
//						queryOptions
//				) );

				_queue.start(
						function ():void
						{
							dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_OK ) );
						},
						function ( error:String ):void
						{
							APM.io.writeError( NAME, error );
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


		////////////////////////////////////////////////////////
		//  INTERNALS
		//

		/**
		 * Removes the named flag from _parameters and returns whether it was present.
		 */
		private function extractFlag( flag:String ):Boolean
		{
			for (var i:int = _parameters.length - 1; i >= 0; --i)
			{
				if (_parameters[ i ] == flag)
				{
					_parameters.splice( i, 1 );
					return true;
				}
			}
			return false;
		}

	}
}
