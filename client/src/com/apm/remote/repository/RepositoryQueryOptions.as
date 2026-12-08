/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		30/9/2021
 */
package com.apm.remote.repository
{
	import flash.net.URLVariables;
	
	
	public class RepositoryQueryOptions
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//
		
		private static const TAG:String = "RepositoryQueryOptions";
		
		
		////////////////////////////////////////////////////////
		//  VARIABLES
		//
		
		
		private var _includePrerelease:Boolean = false;
		
		public function get includePrerelease():Boolean { return _includePrerelease; }
		public function set includePrerelease( value:Boolean ):void { _includePrerelease = value; }
		
		
		private var _type:String = null;
		
		public function get type():String { return _type; }
		public function set type( value:String ):void { _type = value; }
		
		
		private var _includeTemplates:Boolean = false;
		
		public function get includeTemplates():Boolean { return _includeTemplates; }
		public function set includeTemplates( value:Boolean ):void { _includeTemplates = value; }
		
		
		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//
		
		public function RepositoryQueryOptions()
		{
		}
		
		
		public function setIncludePrerelease( includePrerelease:Boolean = true ):RepositoryQueryOptions
		{
			_includePrerelease = includePrerelease;
			return this;
		}
		
		
		public function setType( type:String ):RepositoryQueryOptions
		{
			_type = type;
			return this;
		}
		
		
		public function setIncludeTemplates( includeTemplates:Boolean = true ):RepositoryQueryOptions
		{
			_includeTemplates = includeTemplates;
			return this;
		}
		
		
		public function clone():RepositoryQueryOptions
		{
			var copy:RepositoryQueryOptions = new RepositoryQueryOptions();
			copy.includePrerelease = _includePrerelease;
			copy.type = _type;
			copy.includeTemplates = _includeTemplates;
			return copy;
		}
		
		
		public function toURLVariables():URLVariables
		{
			var vars:URLVariables = new URLVariables();
			apply( vars );
			return vars;
		}
		
		
		public function apply( variables:URLVariables ):URLVariables
		{
			variables["includePrerelease"] = includePrerelease;
			if (_type != null && _type.length > 0)
			{
				variables["type"] = _type;
			}
			if (_includeTemplates)
			{
				variables["includeTemplates"] = true;
			}
			
			return variables;
		}
		
		
		//
		//
		//
		
		public static function fromParameters( parameters:Array ):RepositoryQueryOptions
		{
			var repoQueryOptions:RepositoryQueryOptions = null;
			if (parameters != null)
			{
				for (var i:int = parameters.length-1; i >= 0; --i)
				{
					var param:String = parameters[i];
					if (param == "--include-prerelease")
					{
						parameters.splice( i, 1 );
						if (repoQueryOptions == null) repoQueryOptions = new RepositoryQueryOptions();
						repoQueryOptions.setIncludePrerelease();
					}
				}
			}
			return repoQueryOptions;
		}
		
	}
}
