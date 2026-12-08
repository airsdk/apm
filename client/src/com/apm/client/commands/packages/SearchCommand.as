/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		18/5/2021
 */
package com.apm.client.commands.packages
{
	import com.apm.client.APM;
	import com.apm.client.commands.Command;
	import com.apm.client.io.utils.ListOutput;
	import com.apm.client.events.CommandEvent;
	import com.apm.client.repositories.PackageResolver;
	import com.apm.data.packages.PackageDefinition;
	import com.apm.remote.repository.RepositoryQueryOptions;
	
	import flash.events.EventDispatcher;
	
	
	public class SearchCommand extends EventDispatcher implements Command
	{
		
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//
		
		private static const TAG:String = "SearchCommand";
		
		
		public static const NAME:String = "search";
		
		
		////////////////////////////////////////////////////////
		//  VARIABLES
		//
		
		private var _parameters:Array;
		
		
		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//
		
		public function SearchCommand()
		{
			super();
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
			return "search for a dependency in the repository";
		}
		
		
		public function get usage():String
		{
			return description + "\n" +
				   "\n" +
				   "apm search <foo>                 search for a package containing <foo> in the repository\n" +
				   "apm search --type <type>         list packages of the specified type (ane, swc, src, template)\n" +
				   "apm search <foo> --type <type>   search for a package of the specified type\n" +
				   "\n" +
				   "options: \n" +
				   "  --type <type>                  filter search results by package type (ane, swc, src, template)\n" +
				   "  --include-prerelease           includes pre-release package versions in the search"
			;
		}
		
		
		private static function isValidType( type:String ):Boolean
		{
			return type == PackageDefinition.TYPE_ANE
					|| type == PackageDefinition.TYPE_SWC
					|| type == PackageDefinition.TYPE_SRC
					|| type == PackageDefinition.TYPE_TEMPLATE;
		}
		
		
		public function execute():void
		{
			if (_parameters == null || _parameters.length == 0)
			{
				APM.io.writeLine( "no search params provided" );
				dispatchEvent( new CommandEvent( CommandEvent.PRINT_USAGE, NAME ) );
				dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
				return;
			}
			
			var packageType:String = null;
			var queryParts:Array = [];
			for (var p:int = 0; p < _parameters.length; p++)
			{
				var param:String = String( _parameters[ p ] );
				if (param == "--type" || param == "-t")
				{
					if (p + 1 >= _parameters.length)
					{
						APM.io.writeError( NAME, "Missing value for " + param );
						dispatchEvent( new CommandEvent( CommandEvent.PRINT_USAGE, NAME ) );
						dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
						return;
					}
					packageType = String( _parameters[ ++p ] ).toLowerCase();
				}
				else if (param.indexOf( "--type=" ) == 0)
				{
					packageType = param.substr( "--type=".length ).toLowerCase();
				}
				else if (param.indexOf( "-t=" ) == 0)
				{
					packageType = param.substr( "-t=".length ).toLowerCase();
				}
				else
				{
					queryParts.push( param );
				}
			}
			
			if (packageType != null && !isValidType( packageType ))
			{
				APM.io.writeError( NAME, "Invalid package type '" + packageType + "'. Must be one of: ane, swc, src, template" );
				dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
				return;
			}
			
			var query:String = queryParts.join( " " );
			if (query.length == 0 && packageType == null)
			{
				APM.io.writeLine( "no search params provided" );
				dispatchEvent( new CommandEvent( CommandEvent.PRINT_USAGE, NAME ) );
				dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
				return;
			}
			
			var options:RepositoryQueryOptions = PackageResolver.instance.getDefaultQueryOptions();
			options = (options != null) ? options.clone() : new RepositoryQueryOptions();
			if (packageType != null)
			{
				options.setType( packageType );
			}
			
			var typeLabel:String = (packageType != null) ? packageType + " " : "";
			var spinnerMsg:String = (query.length > 0)
					? "Searching " + typeLabel + "packages for : " + query
					: "Searching " + typeLabel + "packages";
			APM.io.showSpinner( spinnerMsg );
			
			PackageResolver.instance.search(
					query,
					options,
					function ( success:Boolean, packages:Vector.<PackageDefinition> ):void
					{
						APM.io.stopSpinner( success, "Search complete" );
						
						if (success)
						{
							var results:Vector.<PackageDefinition> = new Vector.<PackageDefinition>();
							if (packages != null)
							{
								for each (var pkg:PackageDefinition in packages)
								{
									if (packageType == null || (pkg != null && pkg.type != null && pkg.type.toLowerCase() == packageType))
									{
										results.push( pkg );
									}
								}
							}
							
							var summary:String = "found [" + results.length + "] matching " + typeLabel + "package(s)";
							if (query.length > 0) summary += " for search '" + query + "'";
							APM.io.writeLine( summary );
							if (results.length > 0)
							{
								for (var i:int = 0; i < results.length; i++)
								{
									APM.io.writeLine(
											ListOutput.marker(i == results.length - 1) +
											results[ i ].toDescriptiveString()
									);
								}
							}
							else
							{
								APM.io.writeLine( ListOutput.marker() + "no matching packages found" );
							}
							dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_OK ) );
						}
						else
						{
							APM.io.writeLine( "error connecting to repository server" );
							dispatchEvent( new CommandEvent( CommandEvent.COMPLETE, APM.CODE_ERROR ) );
						}
					}
			);
		}
		
	}
	
}
